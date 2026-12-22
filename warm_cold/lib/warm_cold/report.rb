require "set"

module WarmCold
  # One entry per cached thing that went stale, however many writes and pages show it.
  class Report
    BY_DESIGN = 3600 # an entry that expires within the hour is old on purpose
    EXAMPLES = 3

    def initialize(findings:, comparisons:, errors:, plan:, pages:)
      @opened = pages.size
      @by_design, @findings = findings.partition { |finding| finding["expires_in"]&.<=(BY_DESIGN) }
      @comparisons, @errors, @plan, @pages = comparisons, errors, plan, pages.select(&:cached?)
    end

    def compared = @comparisons.reject { |row| row["skipped"] || row["pages"].empty? }
    def ok? = @findings.empty? && compared.any?

    def to_s
      [ *causes, *expiring, *coverage, verdict ].join("\n")
    end

    private
      def causes
        @findings.group_by { |finding| finding["cause"] }.sort_by { |_, same| -same.size }.each_with_index.flat_map do |(cause, same), index|
          events = same.group_by { |finding| finding["event"] }
          [ "", "#{index + 1}. #{cause}", *events.first(EXAMPLES).flat_map { |event, found| example(event, found) }, *("   also after: #{events.keys.drop(EXAMPLES).join(", ")}" if events.size > EXAMPLES) ]
        end
      end

      def example(event, found)
        finding = found.first
        old, new = finding["diff"].first
        [ "   #{finding["kind"] == "viewer" ? "for" : "after"} #{event}: #{finding["page"]}#{" and #{found.size - 1} more" if found.size > 1}",
          "     served  #{old.strip.empty? ? "(nothing)" : old.strip}", "     fresh   #{new.strip.empty? ? "(nothing)" : new.strip}", "     example #{finding["spec"]}" ]
      end

      def expiring
        return [] if @by_design.empty?
        [ "", "Old on purpose, not counted (the entry expires by itself):", *@by_design.group_by { |finding| finding["cause"] }.map { |cause, same| "   #{cause}: #{same.first["expires_in"]} s" } ]
      end

      def coverage
        return [ "" ] if @pages.empty?
        writes, viewers = compared.partition { |row| row["kind"] == "write" }
        reached = @comparisons.map { |row| row["claim"] }.compact.uniq
        done, skipped = writes.map { |row| row["claim"] }.uniq, @comparisons.count { |row| row["skipped"] }
        never = @pages.reject { |page| compared.any? { |row| row["pages"].include?(page.key) } }
        [ "", "#{done.size} writes compared (#{@plan.claims.size} planned, #{reached.size} reached, the rest touched nothing a cached page reads), #{viewers.size} next-viewer comparisons, #{@pages.size - never.size} of #{@pages.size} cached pages.",
          *("Out of budget: #{skipped} comparisons not made." if skipped.positive?),
          *("Never compared: #{never.map(&:label).first(8).join(", ")}#{" and #{never.size - 8} more" if never.size > 8}" if never.any?),
          *("Changed files that no request in the suite runs: #{@plan.unreached.join(", ")}" if @plan.unreached.any?),
          *(@errors.group_by { |error| error["error"] }.first(5).map { |error, same| "Error in warm_cold itself (#{same.size}x): #{error}" }) ]
      end

      def verdict
        if @pages.empty?
          "FAILED: none of the #{@opened} pages your suite opens uses a cache, so there is nothing to compare."
        elsif compared.empty?
          "FAILED: nothing was compared, so this says nothing about your caches."
        elsif @findings.any?
          stale = @findings.map { |finding| finding["cause"] }.uniq.size
          "FAILED: #{stale} cached #{stale == 1 ? "thing goes" : "things go"} stale."
        elsif @comparisons.any? { |row| row["skipped"] }
          "OK as far as it got: every compared page matches a fresh render, but the budget ran out."
        else
          "OK: every compared page matches a fresh render."
        end
      end
  end
end
