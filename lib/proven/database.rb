# frozen_string_literal: true

module Proven
  # All of the app's databases, seen as one piece of state that can be read,
  # emptied, and put back exactly.
  class Database
    Change = Struct.new(:table, :kind, :id, :details)

    # Display only: these change on almost every write and say little.
    QUIET_COLUMNS = %w[created_at updated_at].freeze

    # The numbers Store::Sqlite reads from the file's header, in its order.
    HEADER = ["PRAGMA user_version", "PRAGMA application_id"].freeze

    # Every database the app is configured to write to in this environment - not
    # only the ones it happens to be connected to already. A model that lives in a
    # second database connects when its class is first loaded, which may well be in
    # the middle of a run.
    def self.open
      configs = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, include_hidden: true).reject(&:replica?)
      raise Unsupported, "이 환경(#{Rails.env})에 설정된 데이터베이스가 없습니다." if configs.empty?

      internal = [ActiveRecord::Base.schema_migrations_table_name, ActiveRecord::Base.internal_metadata_table_name]
      stores = configs.map do |config|
        adapter = config.adapter.to_s
        unless adapter == "sqlite3"
          raise Unsupported, "아직 sqlite3 어댑터만 지원합니다(이 앱: #{adapter}). 지원하지 않는 DB에서는 판정을 내리지 않습니다."
        end

        Store::Sqlite.new(config, internal_tables: internal)
      end
      new(stores.uniq(&:path))
    end

    # +notes+: things the developer should be told about how the databases were found.
    attr_reader :stores, :notes

    def initialize(stores)
      @stores = stores
      @current = nil
      @notes = []
      @original = nil
    end

    # Closes the engine's connections; the next use opens new ones. A connection
    # must not be carried across a fork (see Child).
    def suspend
      @current = nil
      @stores.each(&:suspend)
    end

    # Drops the engine's connections without closing them: for a process that
    # inherited them across a fork and must not touch them (see Child.aside).
    def let_go
      @current = nil
      @stores.each(&:let_go)
    end

    # Sets aside the databases as they were found. From here on put_back returns
    # them to exactly that, whatever happens in between.
    #
    # If that cannot be done for every database (another run holds one of them, or
    # the run is interrupted halfway), nothing has been changed yet, and the copies
    # already made are taken away again: a copy left lying would be put back by the
    # next run, over whatever the developer has done to the database since.
    def keep_original
      @stores.each { |store| @notes << store.keep_original }
      @notes.compact!
      @original = snapshot
    rescue Exception # rubocop:disable Lint/RescueException
      @stores.each(&:abandon_original)
      @original = nil
      raise
    end

    # Puts every database back as it was found, and makes sure of it by reading it.
    # Nothing the engine remembers is trusted here: it may have been interrupted.
    def put_back(keep_copy: false)
      return unless @original

      @current = nil
      @stores.each(&:forget)
      begin
        raise Unsupported, "schema" if @stores.any?(&:schema_changed?)
        # (A database with a full-text index or with triggers is the same again
        # only as a file.)
        raise Unsupported, "file" unless @stores.all?(&:put_back_by_rows?)

        restore(@original)
        raise Unsupported, "untracked" if @stores.any?(&:untracked_changed?)
      rescue StandardError
        # The rows could not simply be put back - whatever the reason, a mistake of
        # this engine included. Copy the files back whole.
        @current = nil
        @stores.each(&:restore_original)
        same =
          begin
            snapshot == @original
          rescue StandardError
            false
          end
        unless same
          raise EngineError,
            "테스트 DB를 실행 전 내용으로 되돌리지 못했습니다(다른 프로세스가 같은 테스트 DB에 쓰고 있을 수 있습니다). " \
            "실행 전의 복사본(*#{Store::Sqlite::ORIGINAL})을 남겨 두었고, 다음 실행이 그것으로 되돌립니다."
        end
      end

      @stores.each(&:release_original) unless keep_copy
      @original = nil
    end

    # Undoes what a proof left behind and the engine does not put back step by
    # step - a change of schema, a write to a table that is not part of the state -
    # so that the next proof starts from the databases as they were found.
    def settle_schema
      return unless @original && @stores.any? { |store| store.schema_changed? || store.untracked_changed? }

      @current = nil
      @stores.each(&:restore_original)
    end

    # A database the app writes to that is not among the ones kept here: opened in
    # the middle of a run, from outside the configuration.
    def stranger
      pools = ActiveRecord::Base.connection_handler.connection_pool_list(:writing)
      return nil if pools == @known_pools

      pools.each do |pool|
        config = pool.db_config
        path = config.adapter.to_s == "sqlite3" && File.expand_path(config.database.to_s, Rails.root)
        path = File.realpath(path) if path && File.exist?(path)
        return "#{config.adapter} #{config.database}" unless path && @stores.any? { |store| store.path == path }
      end
      @known_pools = pools
      nil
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
    # Until that reading is done, nothing is assumed about what the databases hold.
    def restore(target)
      current = snapshot
      return if current == target

      @current = nil
      @stores.each(&:forget)
      @stores.each_with_index do |store, index|
        store.restore(target.images[index], current.images[index])
      end
      @current = Snapshot.new(@stores.map(&:image))
      return if @current == target

      raise EngineError,
        "데이터베이스를 저장해 둔 상태로 되돌렸지만 내용이 일치하지 않습니다. " \
        "다른 프로세스(예: 같은 테스트 DB로 돌고 있는 rails test)나 앱이 띄운 스레드가 그 사이에 쓴 것일 수 있습니다."
    end

    def empty
      Snapshot.new(@stores.map(&:blank))
    end

    # Tables whose columns the database itself fills with the current time.
    def clock_defaults
      @stores.map(&:clock_defaults).reduce({}, :merge)
    end

    # Tables whose columns the database itself fills with a random value.
    def chance_defaults
      @stores.map(&:chance_defaults).reduce({}, :merge)
    end

    # The tables that full-text indexes keep beside themselves (see Store::Sqlite).
    def index_shadows
      @stores.flat_map(&:shadows)
    end

    # Does a trigger or a view of any database call one of SQLite's date functions?
    def time_functions?
      @stores.any?(&:time_functions?)
    end

    def close
      @stores.each(&:close)
    end

    def table_names
      @stores.flat_map { |store| store.tables.map(&:name) }
    end

    # The differences between two snapshots, for showing a trace to a person: rows,
    # and the two things that are state without being rows (an id counter that moved
    # although no row stayed, a number in the file's header).
    def changes(before, after)
      @stores.each_with_index.flat_map do |store, index|
        old_image = before.images[index]
        new_image = after.images[index]
        old_counters = old_image.sequences.to_h { |_, table, counter| [table, counter] }
        new_counters = new_image.sequences.to_h { |_, table, counter| [table, counter] }
        rows = store.tables.flat_map do |table|
          old_rows = old_image.tables[table.name]
          new_rows = new_image.tables[table.name]
          if old_image.parts[table.name] == new_image.parts[table.name]
            moved = old_counters[table.name] != new_counters[table.name]
            next moved ? [Change.new(table.name, :counter, nil, { "다음 id" => [old_counters[table.name].to_i + 1, new_counters[table.name].to_i + 1] })] : []
          end

          table_changes(table, old_rows.to_h { |row| [row[0], row] }, new_rows.to_h { |row| [row[0], row] })
        end
        rows + header_changes(store, old_image.header, new_image.header)
      end
    end

    # Where +actual+ is not +expected+, in a few words for a person: the first few
    # rows that are not the same in both. (For saying what a step did differently
    # the second time it was run.)
    #
    # +timeless+: times are not what is being compared - two cells that are the
    # same but for the times in them are the same.
    def difference(expected, actual, timeless: false)
      places = []
      @stores.each_with_index do |store, index|
        one = expected.images[index]
        other = actual.images[index]
        store.tables.each do |table|
          next if one.parts[table.name] == other.parts[table.name]

          old_rows = one.tables[table.name].to_h { |row| [row[0], row] }
          new_rows = other.tables[table.name].to_h { |row| [row[0], row] }
          (old_rows.keys | new_rows.keys).sort.each do |id|
            old_row = old_rows[id]
            new_row = new_rows[id]
            if old_row.nil? then places << "#{table.name}##{id} 행이 이번에만 있음"
            elsif new_row.nil? then places << "#{table.name}##{id} 행이 이번에는 없음"
            else
              table.columns.each_with_index do |column, position|
                from = old_row[position + 1]
                to = new_row[position + 1]
                next if same?(from, to)
                # Two times in one second: which microsecond each got only says
                # how often the clock had been read. (That their order among the
                # other times differs is said by the caller.)
                next if from.instance_of?(String) && to.instance_of?(String) && Timeline.whole(from) == Timeline.whole(to)
                next if timeless && Timeline.timeless(from) == Timeline.timeless(to)

                places << "#{table.name}##{id}의 #{column}(#{brief(from)} / #{brief(to)})"
              end
            end
            return places.first(3) if places.size >= 3
          end
        end
        places << "#{store.name}의 다음 id" unless one.sequences == other.sequences || places.any?
        places << "#{store.name}의 #{HEADER.join(", ")}" unless one.header == other.header
      end
      places.first(3)
    end

    private
      def brief(value)
        text = value.inspect
        text.size > 40 ? "#{text[0, 37]}..." : text
      end

      def header_changes(store, old_header, new_header)
        details = {}
        HEADER.each_with_index do |name, position|
          details[name] = [old_header[position], new_header[position]] unless old_header[position] == new_header[position]
        end
        details.empty? ? [] : [Change.new(store.name, :header, nil, details)]
      end

      def table_changes(table, old_rows, new_rows)
        changes = []
        (old_rows.keys | new_rows.keys).sort.each do |id|
          old_row = old_rows[id]
          new_row = new_rows[id]
          if old_row.nil?
            changes << Change.new(table.name, :insert, id, visible(table, new_row))
          elsif new_row.nil?
            changes << Change.new(table.name, :delete, id, visible(table, old_row))
          elsif !same?(old_row, new_row)
            details = {}
            quiet = {}
            table.columns.each_with_index do |column, position|
              from = old_row[position + 1]
              to = new_row[position + 1]
              next if same?(from, to)

              (QUIET_COLUMNS.include?(column) ? quiet : details)[column] = [from, to]
            end
            # (A row of which nothing but its timestamps changed did change: it is
            # the newer one now.)
            changes << Change.new(table.name, :update, id, details.empty? ? quiet : details)
          end
        end
        changes
      end

      # The same value to SQLite, not merely to Ruby ('abc' as text is not 'abc' as a blob).
      def same?(one, other)
        one.equal?(other) || Values.exact(one) == Values.exact(other)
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
