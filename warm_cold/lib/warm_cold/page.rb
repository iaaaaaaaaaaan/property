require "digest"
require "set"

module WarmCold
  # A page the suite opened, remembered by what its address refers to: /boards/{boards.id}.
  # That way it can be opened again in a test whose factories made other records.
  class Page
    CLIENT = %w[ HTTP_HOST HTTP_ACCEPT HTTP_USER_AGENT HTTP_TURBO_FRAME HTTP_X_REQUESTED_WITH HTTP_ACCEPT_LANGUAGE ]
    RECORDS_PER_SLOT = 2
    ADDRESSES = 3
    REMEMBERED = 20

    attr_reader :pieces, :client, :base, :endpoint, :spec, :tables, :files, :seen, :cached_for

    def self.observe(request, env, trace, spec)
      pieces, values = Address.new(request.env, env["action_dispatch.request.path_parameters"], trace.lookups).parts
      new("pieces" => pieces, "client" => request.env.slice(*CLIENT), "base" => "#{env["rack.url_scheme"]}://#{env["HTTP_HOST"]}", "endpoint" => Browser.endpoint(env),
        "spec" => spec, "tables" => trace.reads.to_a, "files" => trace.files.to_a, "seen" => [ values ], "cached_for" => [])
    end

    def self.load(rows) = rows.map { |row| new(row) }.group_by(&:key).map { |_, same| same.reduce(:merge) }

    def initialize(row)
      @pieces, @client, @base, @endpoint, @spec = row.values_at("pieces", "client", "base", "endpoint", "spec")
      @tables, @files, @seen, @cached_for = row.values_at("tables", "files", "seen", "cached_for").map(&:to_set)
    end

    def merge(other)
      tables.merge(other.tables)
      files.merge(other.files)
      other.seen.each { |values| seen << values if seen.size < REMEMBERED }
      @spec = other.spec if other.cached? && !cached? # the example in which the page does use its cache
      cached_for.merge(other.cached_for)
      self
    end

    def cached? = cached_for.any?
    def key = @key ||= Digest::MD5.hexdigest([ pieces, client.values_at("HTTP_ACCEPT", "HTTP_TURBO_FRAME", "HTTP_X_REQUESTED_WITH") ].inspect)
    def label = "GET #{pieces.map { |piece| piece.is_a?(Array) ? "{#{piece.join(".")}}" : piece }.join}"
    def to_h = { pieces:, client:, base:, endpoint:, spec:, cached_for: cached_for.to_a, tables: tables.to_a, files: files.to_a, seen: seen.to_a }

    # Addresses that exist in the database right now, the ones the suite opened first.
    def urls
      slots = pieces.grep(Array).uniq
      return [ base + pieces.join ] if slots.empty?
      remembered = seen.select { |values| slots.zip(values).all? { |slot, value| Records.exist?(*slot, value) } }
      found = slots.map { |slot| Records.latest(*slot, RECORDS_PER_SLOT) }
      made = found.any?(&:empty?) ? [] : found.first.product(*found.drop(1))
      (remembered | made).first(ADDRESSES).map do |values|
        filled = slots.zip(values).to_h
        base + pieces.map { |piece| piece.is_a?(Array) ? ERB::Util.url_encode(filled[piece]) : piece }.join
      end
    end

    def open(url, viewer, validators: {}) = World.sandbox { Browser.get(url, viewer, client:, validators:) }

    # Reads values the way the model does, so that custom id types come out as they appear in an address.
    module Records
      module_function

      def model(table)
        @models ||= {}
        @models[table] ||= ActiveRecord::Base.descendants.find { |model| !model.abstract_class? && model.table_name == table && model.base_class? } || table.classify.safe_constantize
      end

      def exist?(table, column, value) = !!model(table)&.unscoped&.exists?(column => value)
      def latest(table, column, count) = model(table)&.unscoped&.where&.not(column => nil)&.order(column => :desc)&.limit(count)&.distinct&.pluck(column)&.map(&:to_s) || []
    end

    # Splits an address into fixed text and [ table, column ] slots, using the lookups the request made.
    class Address
      def initialize(env, params, lookups)
        @path = "#{env["SCRIPT_NAME"]}#{env["PATH_INFO"]}"
        @query = env["QUERY_STRING"].to_s
        @params = params.to_h.except(:controller, :action, :format).transform_values(&:to_s)
        @controller = params.to_h[:controller].to_s.split("/").last
        @lookups = lookups.group_by(&:first).transform_values { |rows| rows.map { |_, table, column| [ table, column ] } }
      end

      def parts
        pieces, values = [], []
        position = 0
        @params.each do |name, value|
          slot = best(name.to_s, value) or next
          at = @path.index(/(?<![[:alnum:]])#{Regexp.escape(ERB::Util.url_encode(value))}(?![[:alnum:]])/, position) or next
          pieces << @path[position...at] << slot
          values[pieces.grep(Array).uniq.index(slot)] = value
          position = at + ERB::Util.url_encode(value).size
        end
        pieces << @path[position..]
        query(pieces, values)
        [ pieces.chunk_while { |a, b| a.is_a?(String) && b.is_a?(String) }.flat_map { |run| run.first.is_a?(String) ? [ run.join ] : run }.reject { |piece| piece == "" }, values ]
      end

      private
        def query(pieces, values)
          @query.split("&").each_with_index do |pair, index|
            name, value = pair.split("=", 2)
            pieces << (index.zero? ? "?" : "&")
            if value && slot = best(name, CGI.unescape(value), sure: true)
              pieces << "#{name}=" << slot
              values[pieces.grep(Array).uniq.index(slot)] = CGI.unescape(value)
            else
              pieces << pair
            end
          end
        end

        def best(name, value, sure: false)
          name = CGI.unescape(name).delete_suffix("[]")
          slot, score = @lookups[value]&.map { |table, column| [ [ table, column ], score(name, table, column) ] }&.max_by(&:last)
          slot if slot && (score >= 2 || (!sure && score >= 0))
        end

        def score(name, table, column)
          owner = name.delete_suffix("_id").delete_suffix("_slug").pluralize
          score = 0
          score += 3 if table == owner || table.end_with?("_#{owner}")
          score += 2 if name == column && name != "id"
          score += 2 if name == "id" && table == @controller
          score += 1 if column == "id" && name.end_with?("id")
          score -= 1 if column.end_with?("_id") && name != column # a foreign key names another table's record
          score
        end
    end
  end
end
