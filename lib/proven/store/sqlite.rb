# frozen_string_literal: true

require "sqlite3"

module Proven
  module Store
    # Reads and rewrites a whole SQLite database.
    #
    # It works through a connection of its own. The app's Active Record connection -
    # its settings, caches and instrumentation - is never used by the engine, so the
    # app runs against the database exactly as it would without Proven.
    class Sqlite
      Table = Struct.new(:name, :columns, :select_sql, :insert_sql, :insert_from, :key_column)

      attr_reader :path, :tables

      def initialize(db_config, internal_tables:)
        database = db_config.database.to_s
        if database.empty? || database == ":memory:" || database.start_with?("file:")
          raise Unsupported, "SQLite 데이터베이스가 파일이 아니어서(#{database.inspect}) 상태를 저장하고 되돌릴 수 없습니다."
        end

        @path = File.expand_path(database, Rails.root)
        raise Unsupported, "데이터베이스 파일이 없습니다: #{@path}" unless File.exist?(@path)

        @db = SQLite3::Database.new(@path)
        @db.busy_timeout = 5_000
        # Rows are put back exactly as they were read, in any table order, so the
        # engine's own connection must not enforce (or cascade) foreign keys.
        @db.execute("PRAGMA foreign_keys = OFF")
        @internal_tables = internal_tables
        @inserts = {}
        @interned = Hash.new { |hash, name| hash[name] = {} }
        load_schema
      end

      def name
        File.basename(@path)
      end

      # Reads every table. Also remembers the database's version, so that changed?
      # can later tell whether anyone else has committed since.
      def image
        tables = {}
        sequences = nil
        @version = data_version
        @db.transaction(:deferred) do
          @tables.each { |table| tables[table.name] = intern(table.name, @db.execute(table.select_sql)) }
          sequences = read_sequences
        end
        Snapshot::Image.new(tables.freeze, sequences)
      end

      # True if another connection (that is, the app) has committed a change since
      # the last image. SQLite tracks this exactly; our own writes do not count.
      def changed?
        data_version != @version
      end

      # Makes the database hold exactly +target+. +current+ is what it holds now, if
      # known; tables that already match are left alone.
      def restore(target, current = nil)
        changed = @tables.reject { |table| current && current.tables[table.name] == target.tables[table.name] }
        return if changed.empty? && current && current.sequences == target.sequences

        @db.transaction(:immediate) do
          changed.each do |table|
            @db.execute("DELETE FROM #{quote(table.name)}")
            statement = (@inserts[table.name] ||= @db.prepare(table.insert_sql))
            target.tables[table.name].each { |row| statement.execute(*row.drop(table.insert_from)) }
          end
          write_sequences(target.sequences)
        end
      end

      def close
        @inserts.each_value(&:close)
        @inserts.clear
        @db.close
      end

      private
        def load_schema
          objects = @db.execute("SELECT type, name, sql FROM sqlite_master")

          triggers = objects.select { |type, _, _| type == "trigger" }.map { |_, name, _| name }
          unless triggers.empty?
            raise Unsupported, "데이터베이스에 트리거(#{triggers.join(", ")})가 있어 상태를 정확히 되돌릴 수 없습니다."
          end

          @has_sequences = objects.any? { |type, name, _| type == "table" && name == "sqlite_sequence" }
          @tables = objects
            .select { |type, name, _| type == "table" && !name.start_with?("sqlite_") && !@internal_tables.include?(name) }
            .sort_by { |_, name, _| name }
            .map { |_, name, sql| build_table(name, sql.to_s) }
            .freeze
        end

        def build_table(name, sql)
          raise Unsupported, "가상 테이블 #{name}은 아직 다루지 못합니다." if sql.match?(/\ACREATE\s+VIRTUAL\s+TABLE/i)
          raise Unsupported, "WITHOUT ROWID 테이블 #{name}은 아직 다루지 못합니다." if sql.match?(/\bWITHOUT\s+ROWID\b/i)

          # cid, name, type, notnull, default, pk, hidden. Generated columns (hidden 2
          # or 3) are recomputed by SQLite and cannot be inserted.
          info = @db.execute("PRAGMA table_xinfo(#{quote(name)})")
          columns = info.select { |column| column[6] == 0 }.map { |column| column[1] }
          taken = info.map { |column| column[1].downcase }
          rowid = %w[_rowid_ rowid oid].find { |candidate| !taken.include?(candidate) }
          raise Unsupported, "테이블 #{name}의 rowid를 읽을 수 없습니다." unless rowid

          # An INTEGER PRIMARY KEY column is the rowid itself. Otherwise the hidden
          # rowid is part of the state too: it decides the order of unordered scans.
          primary = info.select { |column| column[5] > 0 }
          alias_column = primary.size == 1 && primary[0][2].to_s.casecmp?("integer") ? primary[0][1] : nil
          quoted = columns.map { |column| quote(column) }
          insert_columns = alias_column ? quoted : [rowid, *quoted]

          Table.new(
            name,
            columns.freeze,
            "SELECT #{rowid}, #{quoted.join(", ")} FROM #{quote(name)} ORDER BY #{rowid}",
            "INSERT INTO #{quote(name)} (#{insert_columns.join(", ")}) VALUES (#{insert_columns.map { "?" }.join(", ")})",
            alias_column ? 1 : 0,
            alias_column
          )
        end

        def data_version
          @db.get_first_value("PRAGMA data_version")
        end

        def read_sequences
          return [].freeze unless @has_sequences

          names = @tables.map(&:name)
          @db.execute("SELECT rowid, name, seq FROM sqlite_sequence ORDER BY rowid").select { |_, name, _| names.include?(name) }.freeze
        end

        # The id counters live in an ordinary table. SQLite touches it while rows are
        # being put back, so it is rewritten last, row for row.
        def write_sequences(sequences)
          return unless @has_sequences

          @tables.each { |table| @db.execute("DELETE FROM sqlite_sequence WHERE name = ?", [table.name]) }
          sequences.each { |row| @db.execute("INSERT INTO sqlite_sequence (rowid, name, seq) VALUES (?, ?, ?)", row) }
        end

        # Most states share most of their tables; keep one copy of each table content.
        def intern(name, rows)
          rows.each(&:freeze)
          rows.freeze
          @interned[name][rows] ||= rows
        end

        def quote(identifier)
          %("#{identifier.to_s.gsub('"', '""')}")
        end
    end
  end
end
