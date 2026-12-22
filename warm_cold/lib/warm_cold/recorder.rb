module WarmCold
  # First run: which pages the suite opens, which of them use a cache, and which writes it sends.
  class Recorder
    def initialize
      @pages, @claims = {}, Set.new
    end

    def observe(request, env)
      response, trace = Trace.watch(files: true) { yield }
      Observer.aside { request.read? ? page(request, env, response, trace) : write(env, response, trace) }
      response
    end

    private
      def page(request, env, response, trace)
        return unless response[0] == 200 && response[1].to_h.transform_keys(&:downcase)["content-type"].to_s.match?(Browser::TEXT)
        page = Page.observe(request, env, trace, Observer.spec)
        known = @pages[page.key]
        kind = request.viewer.kind
        page.cached_for << kind if !known&.cached_for&.include?(kind) && uses_cache?(request)
        before = known&.to_h
        @pages[page.key] = known ? known.merge(page) : page
        Log.append("pages", @pages[page.key].to_h) if before != @pages[page.key].to_h
      end

      # Asked on every visit until the answer is yes: many pages use a cache only once there is something to list, or only for visitors.
      def uses_cache?(request)
        store = Store.new
        response = store.in_use { World.sandbox { World.with_jobs { request.replay } } }
        response.trace.conditional || store.written.any?
      end

      def write(env, response, trace)
        return if response[0] >= 400 || trace.writes.empty?
        claim = Write.claim(env, response[0], trace)
        return unless @claims.add?(claim)
        Log.append("writes", claim:, spec: Observer.spec, endpoint: Browser.endpoint(env), tables: trace.writes.to_a, files: trace.files.to_a)
      end
  end
end
