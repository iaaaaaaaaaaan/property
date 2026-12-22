module WarmCold
  # Opens pages, lets something change, and opens them again: once from the cache the first visit left behind,
  # once from an empty cache. The second one is right by definition.
  class Comparison
    Visit = Struct.new(:page, :url)
    Finding = Struct.new(:visit, :cause, :expires_in, :diff, :noise)

    # A change is worth reporting unless the page also differs when nothing changed, at the same time of day.
    def self.run(visits, first:, later:, &change)
      now = Time.now
      found = World.sandbox { new(first, later, now).compare(visits, &change) }
      return [] if found.empty?
      control = World.sandbox { new(later, later, now).compare(found.map(&:visit)) }.group_by(&:visit)
      found.each do |finding|
        noise = finding.noise | control.fetch(finding.visit, []).flat_map { |same| same.diff.map { |pair| Diff.shape(pair) } }
        finding.diff = finding.diff.reject { |pair| noise.include?(Diff.shape(pair)) }.first(6)
      end.reject { |finding| finding.diff.empty? }
    end

    def initialize(first, later, now) = (@first, @later, @now = first, later, now)

    def compare(visits, &change)
      primed = Store.new
      before = World.at(@now) { primed.in_use { visits.index_with { |visit| open(visit, @first) } } }
      World.at(@now + 2) { primed.in_use { World.with_jobs(&change) } } if change
      World.at(@now + 4) { before.filter_map { |visit, seen| check(visit, seen, primed) if seen.ok? || @first != @later } }
    end

    private
      def open(visit, viewer, **options) = World.with_jobs { visit.page.open(visit.url, viewer, **options) }

      def check(visit, seen, primed)
        hits = primed.hits
        warm = primed.in_use { open(visit, @later, validators: @first == @later ? seen.validators : {}) }
        return unless warm.not_modified? || primed.hits > hits # nothing came from a cache, so nothing can be old
        fresh = Store.new
        cold = fresh.in_use { open(visit, @later) }
        served = warm.not_modified? ? seen.text : warm.text
        return if served == cold.text
        again = Store.new.in_use { open(visit, @later) }
        noise = Diff.between(cold.text, again.text).map { |pair| Diff.shape(pair) }
        Finding.new(visit, *cause(visit.page, warm, primed.stale_entry(fresh)), Diff.between(served, cold.text), noise)
      end

      # Rack also answers 304 when the body it just rendered is the same. Then an entry is to blame, not the controller's fresh_when.
      def cause(page, warm, (key, entry))
        if warm.not_modified? && warm.trace.conditional
          [ "#{page.endpoint} answers 304 Not Modified", nil ]
        elsif key
          [ name(key), entry.expires_at && entry.expires_at - Time.now.to_f + 4 ]
        else
          [ "#{page.endpoint} (no single cache key found)", nil ]
        end
      end

      def name(key)
        template, digest, rest = key.partition(/:\h{32}\/?/)
        shape = (digest.empty? ? key : rest).gsub(/\b(?=[a-z]*\d)[0-9a-z]{16,}\b|\h{8,}|\d+/, "#")
        digest.empty? ? "cache key #{shape}" : "fragment #{template.sub(%r{\A(jbuilder/)?views/(v\d+/)?}, "")}, key #{shape}"
      end
  end
end
