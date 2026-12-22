module WarmCold
  # Second run: the planned examples drive the app, and each distinct write is replayed against the cached pages it may affect.
  class Checker
    def initialize
      plan = Log.read("plan").first
      @pages = Page.load(Log.read("pages")).select(&:cached?).index_by(&:key)
      @claims = plan["claims"] # claim => keys of the pages to compare, nil for all of them
      @viewers = plan["viewers"].to_set
      @budget = plan["budget"]
    end

    def observe(request, env)
      Observer.aside { request.read? ? viewers(request) : write(request) }
      yield
    end

    private
      def write(request)
        return if @claims.empty?
        response = nil
        _, jobs = Trace.watch { World.sandbox { World.with_jobs { response = request.replay } } }
        return if response.status >= 400
        claim = Write.claim(response.env, response.status, response.trace)
        return unless @claims.key?(claim)
        only = @claims.delete(claim)
        tables = response.trace.writes | jobs.writes
        pages = @pages.values.select { |page| (only.nil? || only.include?(page.key)) && page.tables.intersect?(tables) }
        [ request.viewer, Viewer.anonymous ].uniq.each do |viewer|
          visits = pages.select { |page| page.cached_for.include?(viewer.kind) }.flat_map { |page| page.urls.map { |url| Comparison::Visit.new(page, url) } }
          compare("write", response.endpoint, visits, claim:, first: viewer, later: viewer) { request.replay }
        end
      end

      def viewers(request)
        return if @viewers.empty?
        response = World.sandbox { World.with_jobs { request.replay } }
        return unless response.ok?
        page = Page.observe(request, response.env, response.trace, nil)
        return unless @viewers.delete?(page.key)
        visits = [ Comparison::Visit.new(@pages.fetch(page.key), "#{page.base}#{request.env["SCRIPT_NAME"]}#{request.env["PATH_INFO"]}?#{request.env["QUERY_STRING"]}".delete_suffix("?")) ]
        World.sandbox do
          others = { "a signed-out visitor" => (Viewer.anonymous if request.viewer != Viewer.anonymous), "someone else" => next_viewer(page.base) }.compact
          others.each do |name, other|
            compare("viewer", "#{name} after the first viewer", visits, first: request.viewer, later: other)
            compare("viewer", "the first viewer after #{name}", visits, first: other, later: request.viewer)
          end
        end
      end

      def compare(kind, event, visits, claim: nil, **viewers, &change)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @deadline ||= started + @budget if @budget
        skipped = @deadline && started > @deadline
        found = skipped || visits.empty? ? [] : Comparison.run(visits, **viewers, &change)
        Log.append("comparisons", kind:, claim:, event:, spec: Observer.spec, pages: visits.map { |visit| visit.page.key }.uniq, skipped:, seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2))
        found.each do |finding|
          Log.append("findings", kind:, event:, spec: Observer.spec, page: finding.visit.page.label, url: finding.visit.url, cause: finding.cause, expires_in: finding.expires_in&.round, diff: finding.diff)
        end
      end

      def next_viewer(base)
        return unless WarmCold.next_viewer_block
        session = ActionDispatch::Integration::Session.new(Browser.app)
        session.host!(URI(base).host)
        answer = WarmCold.next_viewer_block.call(session)
        headers = answer.is_a?(Hash) ? answer.to_h { |name, value| [ name.start_with?("HTTP_") ? name : "HTTP_#{name.upcase.tr("-", "_")}", value.to_s ] } : {}
        cookies = session.cookies.to_hash.map { |name, value| "#{name}=#{Rack::Utils.escape(value)}" }.join("; ")
        headers["HTTP_COOKIE"] = cookies if cookies.present?
        Viewer.new(headers, [])
      end
  end
end
