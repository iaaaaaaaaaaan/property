require "active_support/cache"

module WarmCold
  # A memory store that remembers what was written and whether anything was served from it.
  class Store < ActiveSupport::Cache::MemoryStore
    attr_reader :written, :hits

    def initialize
      @written, @hits = {}, 0
      super(size: 512.megabytes)
    end

    # Turns caching on the way production has it, then puts every controller back exactly as it was.
    def in_use
      controllers = [ ActionController::Base, *ActionController::Base.descendants ]
      settings = controllers.map { |controller| [ controller.config, own_settings(controller.config) ] }
      rails, collection = Rails.cache, ActionView::PartialRenderer.collection_cache
      Rails.cache = ActionView::PartialRenderer.collection_cache = self
      controllers.each { |controller| controller.config.merge!(perform_caching: true, cache_store: self) }
      yield
    ensure
      Rails.cache, ActionView::PartialRenderer.collection_cache = rails, collection
      settings&.each do |config, own|
        config.delete(:perform_caching)
        config.delete(:cache_store)
        config.merge!(own)
      end
    end

    # The smallest entry that has the same key in both stores and different content: that key misses a dependency.
    def stale_entry(fresh)
      written.keys.intersection(fresh.written.keys).filter_map do |key|
        old, new = written[key], fresh.written[key]
        [ key, old ] if old.version == new.version && text(old) != text(new)
      end.min_by { |_, entry| text(entry).size }
    end

    private
      def own_settings(config) = %i[ perform_caching cache_store ].select { |name| config.own_key?(name) }.index_with { |name| config[name] }

      def text(entry) = Diff.tidy(entry.value.is_a?(String) ? entry.value : entry.value.inspect)

      def read_entry(key, **options)
        super.tap { |entry| @hits += 1 if entry && !entry.expired? }
      end

      def write_entry(key, entry, **options)
        @written[key] = entry
        super
      end
  end
end
