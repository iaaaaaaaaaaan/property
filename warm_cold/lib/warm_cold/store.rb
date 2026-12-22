require "active_support/cache"

module WarmCold
  # A memory store that remembers what was written and whether anything was served from it.
  class Store < ActiveSupport::Cache::MemoryStore
    Written = Struct.new(:content, :version, :expires_at)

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
        [ key, old ] if old.version == new.version && old.content != new.content
      end.min_by { |_, entry| entry.content.size }
    end

    private
      # Hash#key? leaves out what a controller only inherits. The config's own key? does not.
      def own_settings(config)
        %i[ perform_caching cache_store ].select { |name| Hash.instance_method(:key?).bind_call(config, name) }.index_with { |name| config[name] }
      end

      # Dumped, because a list of records can look the same while a record inside one of its associations is not.
      def content(value)
        value.is_a?(String) ? Diff.tidy(value) : Marshal.dump(value)
      rescue TypeError
        value.inspect
      end

      def read_entry(key, **options)
        super.tap { |entry| @hits += 1 if entry && !entry.expired? }
      end

      def write_entry(key, entry, **options)
        @written[key] = Written.new(content(entry.value), entry.version, entry.expires_at)
        super
      end
  end
end
