# frozen_string_literal: true

module Proven
  # All of the app's databases, seen as one piece of state that can be read,
  # emptied, and put back exactly.
  class Database
    Change = Struct.new(:table, :kind, :id, :details)

    # Display only: these change on almost every write and say little.
    QUIET_COLUMNS = %w[created_at updated_at].freeze

    def self.open
      handler = ActiveRecord::Base.connection_handler
      pools = handler.connection_pool_list(:writing)
      raise Unsupported, "연결된 데이터베이스가 없습니다." if pools.empty?

      stores = pools.map do |pool|
        adapter = pool.db_config.adapter.to_s
        unless adapter == "sqlite3"
          raise Unsupported, "아직 sqlite3 어댑터만 지원합니다(이 앱: #{adapter}). 지원하지 않는 DB에서는 판정을 내리지 않습니다."
        end

        internal = [pool.schema_migration.table_name, pool.internal_metadata.table_name]
        Store::Sqlite.new(pool.db_config, internal_tables: internal)
      end
      new(stores.uniq(&:path))
    end

    attr_reader :stores

    def initialize(stores)
      @stores = stores
      @current = nil
    end

    # What the databases hold right now. A database the app has not written to
    # since the last look is not read again.
    def snapshot
      images = @stores.each_with_index.map do |store, index|
        @current && !store.changed? ? @current.images[index] : store.image
      end
      @current = @current && images.each_with_index.all? { |image, index| image.equal?(@current.images[index]) } ? @current : Snapshot.new(images)
    end

    # Puts the databases into exactly +target+, then reads them back to make sure.
    def restore(target)
      current = snapshot
      return if current == target

      @stores.each_with_index do |store, index|
        store.restore(target.images[index], current.images[index])
      end
      @current = Snapshot.new(@stores.map(&:image))
      return if @current == target

      raise EngineError, "데이터베이스를 저장해 둔 상태로 되돌렸지만 내용이 일치하지 않습니다."
    end

    def empty
      Snapshot.new(@stores.map do |store|
        Snapshot::Image.new(store.tables.to_h { |table| [table.name, [].freeze] }.freeze, [].freeze)
      end)
    end

    def close
      @stores.each(&:close)
    end

    def table_names
      @stores.flat_map { |store| store.tables.map(&:name) }
    end

    # Row-level differences between two snapshots, for showing a trace to a person.
    def changes(before, after)
      @stores.each_with_index.flat_map do |store, index|
        store.tables.flat_map do |table|
          old_rows = before.images[index].tables[table.name]
          new_rows = after.images[index].tables[table.name]
          next [] if old_rows.equal?(new_rows) || old_rows == new_rows

          table_changes(table, old_rows.to_h { |row| [row[0], row] }, new_rows.to_h { |row| [row[0], row] })
        end
      end
    end

    private
      def table_changes(table, old_rows, new_rows)
        changes = []
        (old_rows.keys | new_rows.keys).sort.each do |id|
          old_row = old_rows[id]
          new_row = new_rows[id]
          if old_row.nil?
            changes << Change.new(table.name, :insert, id, visible(table, new_row))
          elsif new_row.nil?
            changes << Change.new(table.name, :delete, id, visible(table, old_row))
          elsif old_row != new_row
            details = {}
            table.columns.each_with_index do |column, position|
              from = old_row[position + 1]
              to = new_row[position + 1]
              details[column] = [from, to] if from != to && !QUIET_COLUMNS.include?(column)
            end
            changes << Change.new(table.name, :update, id, details) unless details.empty?
          end
        end
        changes
      end

      def visible(table, row)
        details = {}
        table.columns.each_with_index do |column, position|
          value = row[position + 1]
          next if value.nil? || QUIET_COLUMNS.include?(column) || column == table.key_column

          details[column] = value
        end
        details
      end
  end
end
