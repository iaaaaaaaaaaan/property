require "warm_cold/page"

module WarmCold
  # Which writes to compare, with which pages, and the fewest examples that send them.
  class Plan
    attr_reader :claims, :viewers

    def initialize(pages:, writes:, changed: nil)
      @pages, @writes, @changed = pages.select(&:cached?), writes.uniq { |write| write["claim"] }, changed
      touched = changed ? @pages.select { |page| page.files.intersect?(changed.to_set) } : @pages
      @viewers = touched.map(&:key)
      @claims = @pages.empty? ? {} : changed ? affected(touched) : @writes.to_h { |write| [ write["claim"], nil ] }
    end

    def specs
      by_spec = @writes.select { |write| claims.key?(write["claim"]) }.map { |write| write["spec"] }
      (by_spec + @pages.select { |page| viewers.include?(page.key) }.map(&:spec)).compact.uniq
    end

    # Changed files that no request in the suite ran: nothing here can say what they affect.
    def unreached
      ran = @writes.flat_map { |write| write["files"] }.to_set.merge(@pages.flat_map { |page| page.files.to_a })
      @changed.to_a.reject { |file| ran.include?(file) }
    end

    def to_h(budget: nil) = { claims:, viewers:, budget: }

    private
      # A changed file matters to the writes that run it (compare every page) and to the pages that run it (compare every write to their tables).
      def affected(touched)
        @writes.each_with_object({}) do |write, claims|
          if write["files"].to_set.intersect?(@changed.to_set)
            claims[write["claim"]] = nil
          else
            pages = touched.select { |page| page.tables.intersect?(write["tables"].to_set) }
            claims[write["claim"]] = pages.map(&:key) if pages.any?
          end
        end
      end
  end
end
