require "coverage"
require "set"

module WarmCold
  # What one request did: tables read and written, values looked up by column, files run.
  class Trace
    LOOKUP = /["`](\w+)["`]\.["`](\w+)["`] = (?:\$(\d+)|(\?)|'((?:[^']|'')*)'|(\d+))|(\?)/
    READ = /(?:FROM|JOIN)\s+["`]?(\w+)/i
    WRITE = /\A\s*(?:INSERT(?: OR \w+| IGNORE)? INTO|UPDATE|DELETE FROM)\s+["`]?(\w+)/i

    class << self
      attr_accessor :current

      def install
        ActiveSupport::Notifications.subscribe("sql.active_record") { |*, payload| current&.sql(payload) }
        ActiveSupport::Notifications.subscribe(/\Arender_(template|partial|collection|layout)\.action_view\z/) { |*, payload| current&.template(payload[:identifier]) }
        ActionController::ConditionalGet.prepend(Conditional)
      end

      def watch(files: false)
        before, self.current = current, trace = new
        executed if files
        result = yield
        trace.files.merge(executed) if files
        [ result, trace ]
      ensure
        self.current = before
      end

      private
        # Files of the app that ran since the last call.
        def executed
          return [] unless Coverage.running?
          Coverage.result(stop: false, clear: true).filter_map do |file, result|
            lines = result.is_a?(Hash) ? result[:lines] : result
            WarmCold::Trace.relative(file) if file.start_with?(Rails.root.to_s) && lines&.any? { |count| count&.positive? }
          end.compact
        end
    end

    module Conditional
      def fresh_when(...)
        Trace.current&.conditional = true
        super
      end
    end

    def self.relative(file)
      path = file.delete_prefix("#{Rails.root}/")
      path if path.start_with?("app/", "lib/", "enterprise/", "packs/", "engines/", "components/")
    end

    attr_reader :reads, :writes, :lookups, :files
    attr_accessor :conditional

    def initialize = (@reads, @writes, @lookups, @files = Set.new, Set.new, Set.new, Set.new)

    def template(identifier)
      path = Trace.relative(identifier.to_s)
      files << path if path
    end

    def sql(payload)
      return if payload[:name] == "SCHEMA"
      statement = payload[:sql]
      if table = statement[WRITE, 1]
        writes << table
      else
        reads.merge(statement.scan(READ).flatten)
        look_up(statement, payload)
      end
    end

    private
      def look_up(statement, payload)
        position = -1
        statement.scan(LOOKUP) do |table, column, number, mark, text, digits, lone|
          index = number ? number.to_i - 1 : (position += 1 if mark || lone)
          value = index ? bound(payload, index) : (text&.gsub("''", "'") || digits)
          lookups << [ value.to_s, table, column ] if table && !value.nil?
        end
      end

      def bound(payload, index)
        bind = payload[:binds]&.at(index)
        return bind.value if bind.respond_to?(:value)
        casted = payload[:type_casted_binds]
        (casted.respond_to?(:call) ? casted.call : casted)&.at(index)
      end
  end
end
