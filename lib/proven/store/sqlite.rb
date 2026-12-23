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

      # How SQL asks the database's own clock. That clock neither stands still nor
      # follows travel, so whatever is computed from it is outside what Proven sees.
      # ('subsec' given where the time belongs means "now, with its fraction".)
      CLOCK = /\bCURRENT_(?:TIMESTAMP|DATE|TIME)\b|'\s*(?:now|subsec|subsecond)\s*'|\b(?:unixepoch|julianday|datetime|date|time)\s*\(\s*\)|\bstrftime\s*\(\s*'[^']*'\s*\)/i

      # How SQL asks the database for a random value.
      CHANCE = /\b(?:random|randomblob)\s*\(/i

      ORIGINAL = ".proven-original"
      LOCK = ".proven-lock"

      # +clock_defaults+: { table => [columns] } for columns the database itself
      # fills with the current time when an INSERT leaves them out.
      # +chance_defaults+: the same for columns it fills with a random value.
      attr_reader :path, :tables, :clock_defaults, :chance_defaults

      def initialize(db_config, internal_tables:)
        database = db_config.database.to_s
        if database.empty? || database == ":memory:" || database.start_with?("file:")
          raise Unsupported, "SQLite 데이터베이스가 파일이 아니어서(#{database.inspect}) 상태를 저장하고 되돌릴 수 없습니다."
        end

        @path = File.expand_path(database, Rails.root)
        unless File.exist?(@path)
          raise Unsupported, "데이터베이스 파일이 없습니다: #{@path} (bin/rails db:test:prepare로 만들 수 있습니다)"
        end
        # The file itself, whatever name it was reached by: two checkouts that share
        # one database through a link must find each other's lock and copy.
        @path = File.realpath(@path)

        @internal_tables = internal_tables
        @inserts = {}
        @interned = Hash.new { |hash, name| hash[name] = {} }
        load_schema
      end

      # Closes the engine's connection. The next use opens a new one. A connection
      # must not be carried into a forked process, and each process that works on
      # the database (see Explorer) opens its own.
      def suspend
        @inserts.each_value(&:close)
        @inserts.clear
        @db&.close
        @db = nil
        @version = nil
      end

      def name
        File.basename(@path)
      end

      # Reads every table. Also remembers the database's version, so that changed?
      # can later tell whether anyone else has committed since. The version is only
      # remembered once the read is complete: a read that was cut short must not
      # leave behind the belief that nothing has changed.
      def image
        guard do
          version = data_version
          tables = {}
          parts = {}
          profiles = {}
          sequences = header = nil
          db.transaction(:deferred) do
            unless schema_version == @schema_version
              raise Unsupported,
                "실행 중에 데이터베이스(#{name})의 스키마가 바뀌었습니다(표나 인덱스를 만들거나 지우는 코드가 실행됨). " \
                "스키마가 바뀌는 세계는 아직 다루지 못합니다."
            end

            @tables.each do |table|
              tables[table.name], parts[table.name], profiles[table.name] = intern(table.name, db.execute(table.select_sql))
            end
            unless (now = read_untracked) == @untracked
              changed = @untracked_tables.reject { |table| now[table] == @untracked[table] }
              raise Unsupported,
                "앱이 Proven이 상태로 다루지 않는 표(#{changed.join(", ")})의 내용을 바꿨습니다. " \
                "Rails가 스키마를 관리하는 표와 SQLite의 통계 표는 걸음마다 되돌리지 않으므로, 그 내용에 기대는 세계는 확인할 수 없습니다."
            end
            sequences = read_sequences
            header = read_header
          end
          @version = version
          build_image(tables, parts, profiles, sequences, header)
        end
      end

      # The database with every table empty and its id counters gone.
      def blank
        tables = {}
        parts = {}
        profiles = {}
        @tables.each { |table| tables[table.name], parts[table.name], profiles[table.name] = intern(table.name, []) }
        build_image(tables, parts, profiles, [].freeze, @header)
      end

      # True if another connection (that is, the app) has committed a change since
      # the last image. SQLite tracks this exactly; our own writes do not count.
      def changed?
        @version.nil? || data_version != @version
      end

      # After this, the next image is read from the database whatever happened before.
      def forget
        @version = nil
      end

      def schema_changed?
        schema_version != @schema_version
      end

      # True if a table that is not part of the state no longer holds what it held
      # when the run began.
      def untracked_changed?
        read_untracked != @untracked
      end

      # Makes the database hold exactly +target+. +current+ is what it holds now, if
      # known; tables that already hold the very same content are left alone.
      def restore(target, current = nil)
        return if current && current.exact == target.exact

        changed = @tables.reject { |table| current && current.parts[table.name] == target.parts[table.name] }
        guard do
          db.transaction(:immediate) do
            changed.each do |table|
              db.execute("DELETE FROM #{quote(table.name)}")
              statement = (@inserts[table.name] ||= db.prepare(table.insert_sql))
              target.tables[table.name].each { |row| statement.execute(*row.drop(table.insert_from)) }
            end
            write_sequences(target.sequences)
            write_header(target.header) unless current && current.header == target.header
          end
        end
      end

      # ---- the database as it was found ----------------------------------------
      #
      # Before anything runs, the whole file - pages, schema, header - is copied to a
      # file beside it. Normally the rows are simply put back at the end, like after
      # every step. The copy is for when that is not enough or not possible: a block
      # changed the schema, the engine was interrupted, or Proven was killed (then
      # the copy stays, and the next run puts it back first). Copying it back does
      # not depend on anything the engine remembers.

      # Returns a note for the developer if a copy left by an earlier run was used.
      def keep_original
        take_lock
        note = recover_original
        # From here on the database is as the developer left it, and until the new
        # copy is in place there is nothing a later run would have to put back.
        @recovered = true
        sweep(original_path + ".tmp")
        copy = SQLite3::Database.new(original_path + ".tmp")
        begin
          guard { page_copy(db, copy) }
          # The copy inherits write-ahead logging from the file it was taken from;
          # as a single plain file it needs no companions (and SQLite keeps the
          # journal mode of the database it is later copied back into).
          copy.execute("PRAGMA journal_mode = DELETE")
        ensure
          copy.close
        end
        File.rename(original_path + ".tmp", original_path)
        note
      end

      # Puts the file back as it was found. The copy is kept until release_original.
      def restore_original
        saved = SQLite3::Database.new(original_path, readonly: true)
        begin
          guard { page_copy(saved, db) }
        ensure
          saved.close
        end
        forget
        # The schema is the original one again. SQLite numbers it anew on every
        # copy, so the number to compare against is read again.
        @schema_version = schema_version
      end

      def release_original
        sweep(original_path)
        return unless @lock

        File.delete(@lock.path) if File.exist?(@lock.path)
        @lock.close
        @lock = nil
      end

      # Gives up a keep_original that did not get to its end (or whose run is being
      # called off before anything was changed). If the database is known to be as
      # it was found, no copy is left behind. If even that is not known - the run
      # was stopped while an older copy was being put back - that copy stays, for
      # the next run to finish the job.
      def abandon_original
        return unless @lock

        if @recovered
          sweep(original_path + ".tmp")
          sweep(original_path)
          File.delete(@lock.path) if File.exist?(@lock.path)
        end
        @lock.close
        @lock = nil
      end

      def close
        suspend
        @lock&.close
        @lock = nil
      end

      private
        # One run at a time. The lock is on a file beside the database; a run that
        # finishes deletes that file, so having the lock only counts if the file is
        # still the one at that path.
        def take_lock
          3.times do
            lock = File.open(@path + LOCK, File::RDWR | File::CREAT, 0o644)
            unless lock.flock(File::LOCK_EX | File::LOCK_NB)
              lock.close
              raise Unsupported, "다른 Proven 실행이 같은 데이터베이스(#{@path})를 쓰고 있습니다. 끝난 뒤에 다시 실행해 주세요."
            end
            if File.exist?(lock.path) && File.stat(lock.path).ino == lock.stat.ino
              @lock = lock
              return
            end
            lock.close
          end
          raise Unsupported, "데이터베이스(#{@path})의 잠금 파일을 잡지 못했습니다. 다른 Proven 실행이 막 끝나는 중일 수 있습니다. 다시 실행해 주세요."
        end

        # The engine's own connection, opened when first needed.
        def db
          @db ||= begin
            handle = SQLite3::Database.new(@path)
            # Waits for a lock without holding Ruby's global lock, so that a thread of
            # the app that is in the middle of a write can finish it.
            handle.busy_handler_timeout = 5_000
            # Rows are put back exactly as they were read, in any table order, so the
            # engine's own connection must not enforce (or cascade) foreign keys.
            handle.execute("PRAGMA foreign_keys = OFF")
            handle
          end
        end

        def load_schema
          @schema = db.execute("SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name")
          @schema_version = schema_version
          @header = read_header

          triggers = @schema.select { |type, *| type == "trigger" }.map { |_, name, *| name }
          unless triggers.empty?
            raise Unsupported, "데이터베이스에 트리거(#{triggers.join(", ")})가 있어 상태를 정확히 되돌릴 수 없습니다."
          end

          clocked = @schema.select { |type, _, _, sql| type == "view" && sql.to_s.match?(CLOCK) }.map { |_, name, *| name }
          unless clocked.empty?
            raise Unsupported, "뷰(#{clocked.join(", ")})가 데이터베이스의 현재 시각을 씁니다. 그 시각은 Proven이 멈춰 둔 시계를 따르지 않습니다."
          end

          drawing = @schema.select { |type, _, _, sql| type == "view" && sql.to_s.match?(CHANCE) }.map { |_, name, *| name }
          unless drawing.empty?
            raise Unsupported, "뷰(#{drawing.join(", ")})가 데이터베이스에게 무작위 값을 요청합니다(random()). 읽을 때마다 달라지는 값으로는 " \
                               "모든 경우를 다 봤다고 말할 수 없습니다."
          end

          # Tables that are not part of any state: the ones Rails keeps its own records
          # in, and SQLite's statistics. Nothing is meant to write to them during a run.
          @untracked_tables = @schema
            .select { |type, name, *| type == "table" && (@internal_tables.include?(name) || name.match?(/\Asqlite_stat\d\z/)) }
            .map { |_, name, *| name }.freeze
          @untracked = read_untracked
          @has_sequences = @schema.any? { |type, name, *| type == "table" && name == "sqlite_sequence" }
          @clock_defaults = {}
          @chance_defaults = {}
          @coarse = {}
          @tables = @schema
            .select { |type, name, *| type == "table" && !name.start_with?("sqlite_") && !@internal_tables.include?(name) }
            .map { |_, name, _, sql| build_table(name, sql.to_s) }
            .freeze
        end

        def build_table(name, sql)
          raise Unsupported, "가상 테이블 #{name}은 아직 다루지 못합니다." if sql.match?(/\ACREATE\s+VIRTUAL\s+TABLE/i)
          raise Unsupported, "WITHOUT ROWID 테이블 #{name}은 아직 다루지 못합니다." if sql.match?(/\bWITHOUT\s+ROWID\b/i)

          # cid, name, type, notnull, default, pk, hidden. Generated columns (hidden 2
          # or 3) are recomputed by SQLite and cannot be inserted.
          info = db.execute("PRAGMA table_xinfo(#{quote(name)})")
          columns = info.select { |column| column[6] == 0 }.map { |column| column[1] }
          taken = info.map { |column| column[1].downcase }
          rowid = %w[_rowid_ rowid oid].find { |candidate| !taken.include?(candidate) }
          raise Unsupported, "테이블 #{name}의 rowid를 읽을 수 없습니다." unless rowid

          clocked = info.select { |column| column[4].to_s.match?(CLOCK) }.map { |column| column[1] }
          @clock_defaults[name] = clocked.freeze unless clocked.empty?
          drawn = info.select { |column| column[4].to_s.match?(CHANCE) }.map { |column| column[1] }
          @chance_defaults[name] = drawn.freeze unless drawn.empty?
          # A date-and-time column declared with fewer than six digits after the
          # second cannot tell apart two readings of Proven's clock (see Timeline).
          coarse = columns.each_with_index.select do |column, _|
            info.find { |entry| entry[1] == column }[2].to_s.match?(/(?:datetime|timestamp)\s*\(\s*[0-5]\s*\)/i)
          end
          @coarse[name] = coarse.to_h { |column, position| [position + 1, column] }.freeze unless coarse.empty?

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

        def build_image(tables, parts, profiles, sequences, header)
          Snapshot::Image.new(tables.freeze, sequences, header, Marshal.dump([parts.values, sequences, header]).freeze,
            parts.freeze, profiles.freeze)
        end

        def data_version
          db.get_first_value("PRAGMA data_version")
        end

        def schema_version
          db.get_first_value("PRAGMA schema_version")
        end

        def read_untracked
          @untracked_tables.to_h { |table| [table, db.execute("SELECT * FROM #{quote(table)} ORDER BY rowid")] }
        end

        # Two numbers an app may keep in the file's header. They are state as well.
        def read_header
          [db.get_first_value("PRAGMA user_version"), db.get_first_value("PRAGMA application_id")].freeze
        end

        def write_header(header)
          db.execute("PRAGMA user_version = #{Integer(header[0])}")
          db.execute("PRAGMA application_id = #{Integer(header[1])}")
        end

        def read_sequences
          return [].freeze unless @has_sequences

          names = @tables.map(&:name)
          db.execute("SELECT rowid, name, seq FROM sqlite_sequence ORDER BY rowid").select { |_, name, _| names.include?(name) }.freeze
        end

        # The id counters live in an ordinary table. SQLite touches it while rows are
        # being put back, so it is rewritten last, row for row.
        def write_sequences(sequences)
          return unless @has_sequences

          @tables.each { |table| db.execute("DELETE FROM sqlite_sequence WHERE name = ?", [table.name]) }
          sequences.each { |row| db.execute("INSERT INTO sqlite_sequence (rowid, name, seq) VALUES (?, ?, ?)", row) }
        end

        # Most states share most of their tables; keep one copy of each table content.
        # Contents are told apart by their exact dump, never by ==: to Ruby the text
        # 'abc' equals the blob x'616263', and 0.0 equals -0.0, but to SQLite - and so
        # to the app - they are different values.
        def intern(name, rows)
          exact = Marshal.dump(rows)
          @interned[name][exact] ||= begin
            exact.freeze
            [rows.each(&:freeze).freeze, exact, Timeline.of_rows(rows, exact, @coarse[name] || Timeline::NONE)].freeze
          end
        end

        # Copies every page of +source+ over +destination+ (SQLite's online backup).
        def page_copy(source, destination)
          backup = SQLite3::Backup.new(destination, "main", source, "main")
          waited = 0.0
          loop do
            case backup.step(-1)
            when SQLite3::Constants::ErrorCode::DONE then break
            when SQLite3::Constants::ErrorCode::BUSY, SQLite3::Constants::ErrorCode::LOCKED
              raise SQLite3::BusyException, "database is locked" if waited >= 5.0

              sleep 0.05
              waited += 0.05
            else
              raise EngineError, "데이터베이스 파일(#{name})을 통째로 복사하지 못했습니다."
            end
          end
        ensure
          backup&.finish
        end

        # A copy left behind means an earlier run was killed before it could put the
        # database back. It is put back now - unless the database has been rebuilt
        # since (db:test:prepare, a new migration): then the database is as the
        # developer wants it, and the copy is what is out of date.
        def recover_original
          return nil unless File.exist?(original_path)

          saved = SQLite3::Database.new(original_path, readonly: true)
          same =
            begin
              same_database?(saved)
            rescue SQLite3::Exception
              false
            end
          if same
            guard { page_copy(saved, db) }
            saved.close
            forget
            load_schema
            "이전 실행이 끝까지 가지 못해서 테스트 DB(#{name})에 탐색하던 내용이 남아 있었습니다. 그 실행 전의 내용으로 되돌렸습니다."
          else
            saved.close
            sweep(original_path)
            "이전 실행이 남긴 복사본(#{File.basename(original_path)})은 쓰지 않고 지웠습니다. 그 뒤에 테스트 DB를 새로 만든 것으로 보입니다."
          end
        end

        # Rails writes down, inside the database, which migrations it has run and when
        # the database was built. Proven never touches those tables and neither does
        # an app, so they tell a database that was merely left dirty (the same, to the
        # second) from one that was built anew. Without them, the schema has to do.
        def same_database?(saved)
          records = lambda do |database|
            tables = database.execute("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name").flatten & @internal_tables
            tables.map { |table| [table, database.execute("SELECT * FROM #{quote(table)} ORDER BY rowid")] }
          end
          mine = records.call(db)
          return mine == records.call(saved) unless mine.empty?

          saved.execute("SELECT type, name, tbl_name, sql FROM sqlite_master ORDER BY type, name") == @schema
        end

        # Removes a database file together with whatever SQLite may have put beside it.
        def sweep(file)
          ["", "-journal", "-wal", "-shm"].each { |suffix| File.delete(file + suffix) if File.exist?(file + suffix) }
        end

        def original_path
          @path + ORIGINAL
        end

        def guard
          yield
        rescue SQLite3::BusyException, SQLite3::LockedException
          raise Unsupported,
            "데이터베이스(#{name})가 잠겨 있어 읽거나 되돌릴 수 없습니다. 다른 프로세스가 같은 테스트 DB를 쓰고 있거나, " \
            "블록이 트랜잭션을 연 채로 끝났을 수 있습니다."
        end

        def quote(identifier)
          %("#{identifier.to_s.gsub('"', '""')}")
        end
    end
  end
end
