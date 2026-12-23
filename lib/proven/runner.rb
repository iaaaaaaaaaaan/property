# frozen_string_literal: true

module Proven
  # Finds the proof files and has each proof run against the app's test database,
  # which is put back exactly as it was found when the run ends - whatever happens.
  #
  # The process that holds the Runner boots the app and looks after the database.
  # It loads no proof file and runs no code of the app. Each proof file is loaded,
  # and its proofs run, in a process of its own (see Child), so that nothing a file
  # does when it is loaded - a helper it requires, a class it reopens - can reach
  # the proofs of another file.
  class Runner
    DEFAULT_GLOBS = ["test/proofs/**/*_proof.rb", "spec/proofs/**/*_proof.rb", "proofs/**/*_proof.rb"].freeze
    # SQL that names a table reads or writes rows. (SELECT sqlite_version(), SELECT 1
    # and a PRAGMA name none.)
    ROWS = /\b(?:FROM|INTO|UPDATE|JOIN)\b/i

    # Listens, for as long as the block runs, to the SQL the app runs on rows, and
    # returns it with where in the app it came from: [[sql, "file:line" or nil], ...].
    def self.listen_for_rows
      statements = []
      root = "#{Dir.pwd}/"
      listener = ActiveSupport::Notifications.monotonic_subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
        sql = payload[:sql].to_s
        next if %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] || statements.size >= 20 || !sql.match?(ROWS)

        place = caller_locations.find { |frame| frame.path.start_with?(root) && !frame.path.include?("/vendor/") }
        statements << [sql, place && "#{place.path.delete_prefix(root)}:#{place.lineno}"]
      end
      yield
      statements
    ensure
      ActiveSupport::Notifications.unsubscribe(listener) if listener
    end

    # Things the developer should be told that are not about any one proof.
    attr_reader :notes

    # +boot+: what the app did to the database while it booted, if anything (see CLI).
    def initialize(paths: [], budget: {}, only: nil, progress: nil, keep_going: false, boot: nil)
      @keep_going = keep_going
      @boot = boot
      @paths = paths
      @budget = budget
      @only = only
      @progress = progress
      @notes = []
    end

    def run
      unless Rails.env.test?
        raise Unsupported, "Proven은 test 환경에서만 실행합니다(지금: #{Rails.env}). 다른 환경의 데이터는 건드리지 않습니다."
      end

      files = proof_files
      instant = Time.now.utc.change(usec: 0)
      database = Database.open
      begin
        database.keep_original
        @notes.concat(database.notes)
        # First every file is read once, together, so that a mistake in any of them
        # is reported before anything runs.
        plan = Child.run("증명 파일 읽기", database: database) { survey(files, database) }
        plan.flat_map do |file, proofs|
          database.settle_schema
          Child.run("#{relative(file)}의 증명 실행", database: database) { prove(file, proofs, database, instant) }
        end
      ensure
        without_interruption do
          # If a process this run started may still be alive, it may still write. The
          # databases are put back all the same, but the copy stays where it is: the
          # next run starts by putting it back once more.
          lingering = Child.lingering
          database.put_back(keep_copy: lingering)
          database.close
          if lingering
            warn "proven: 이 실행이 띄운 프로세스가 아직 끝나지 않았을 수 있습니다. 테스트 DB는 실행 전 내용으로 되돌렸지만, 그 프로세스가 " \
                 "이 뒤에 쓸 수도 있어서 실행 전의 복사본(*#{Store::Sqlite::ORIGINAL})을 남겨 둡니다. 다음 실행이 시작할 때 그것으로 한 번 더 되돌립니다."
          end
        end
      end
    end

    private
      # Ctrl-C while the databases are being put back would leave them half done.
      # The signal is held until that is finished, and then delivered as usual.
      def without_interruption
        held = nil
        previous = %w[INT TERM HUP].to_h { |signal| [signal, Signal.trap(signal) { held ||= signal }] }
        yield
      ensure
        previous&.each { |signal, handler| Signal.trap(signal, handler || "DEFAULT") }
        Process.kill(held, Process.pid) if held
      end

      # Loads one file and runs the proofs the survey found in it. The survey read
      # all the files together; here the file is read alone. A proof must come out
      # the same both times: one that declares less when read alone (because some
      # class it lists was loaded by another file, say) would be run with less than
      # its author sees in the file.
      def prove(file, expected, database, instant)
        start_empty(database)
        statements = Runner.listen_for_rows { load_file(file) }
        boot = @boot || loading_note(file, statements)
        proofs = expected.map do |label, declared|
          proof = Proof.all.find { |candidate| candidate.label == label } or raise DefinitionError,
            "#{relative(file)}: 증명 #{label}은(는) 다른 증명 파일과 함께 읽을 때만 정의됩니다. " \
            "증명 파일은 혼자서도 읽을 수 있어야 합니다(필요한 파일은 그 안에서 require 하세요)."
          now = proof.declared
          unless now == declared
            only_together = declared - now
            only_alone = now - declared
            raise DefinitionError,
              "#{relative(file)}: 증명 #{label}이(가) 선언하는 내용이, 증명 파일을 모두 함께 읽을 때와 이 파일만 읽을 때 서로 다릅니다" \
              "(#{[("함께 읽을 때만: #{only_together.join(", ")}" if only_together.any?), ("혼자 읽을 때만: #{only_alone.join(", ")}" if only_alone.any?)].compact.join("; ")}). " \
              "증명이 무엇을 선언하는지가 그때까지 로드된 클래스나 읽는 순서에 따라 달라지면 안 됩니다" \
              "(예: ApplicationRecord.descendants로 성질을 만들면, 아직 로드되지 않은 모델은 빠집니다)."
          end
          proof
        end
        proofs.map do |proof|
          proof.definition.validate!(proof.label)
          database.settle_schema
          Explorer.new(
            proof, database: database, instant: instant, budget: @budget, progress: @progress, keep_going: @keep_going, boot: boot
          ).run
        end
      end

      # Which proofs each file holds: [[file, [labels]], ...]. Everything the given
      # files define is run. A file that defines nothing, or a path that matches
      # nothing, is an error: leaving it out without a word would read as "verified".
      def survey(files, database)
        start_empty(database)
        marks = Proof.all.to_h { |proof| [proof, proof.own.mark] }
        found = []
        files.each do |file|
          fresh = load_file(file)
          here = []
          Proof.all.each do |proof|
            mark = proof.own.mark
            if !marks.key?(proof)
              here << proof
            elsif marks[proof] != mark
              raise DefinitionError,
                "#{relative(file)}이(가) 다른 파일(#{relative(proof.source_file)})에서 정의한 증명 #{proof.label}에 내용을 더했습니다. " \
                "같은 이름의 증명 클래스가 두 파일에 있지 않은지 확인하세요. 증명 하나는 한 파일에 적어 주세요."
            end
            marks[proof] = mark
          end
          if here.empty? && fresh
            raise DefinitionError, "#{relative(file)}: 증명이 없습니다(Proven::Proof를 상속한 클래스를 찾지 못했습니다)."
          end

          found << [file, here]
        end

        plan = found.filter_map do |file, proofs|
          # A class with nothing to verify is only left out if other proofs build on it.
          proofs = proofs.select { |proof| proof.runnable? || proof.subclasses.empty? }
          proofs = proofs.select { |proof| proof.label.include?(@only) } if @only
          proofs.each { |proof| proof.definition.validate!(proof.label) }
          proofs = proofs.sort_by { |proof| [proof.source_line.to_i, proof.label] }
          repeated = proofs.map(&:label).tally.find { |_, count| count > 1 }
          raise DefinitionError, "#{relative(file)}: 이름이 같은 증명이 둘 있습니다(#{repeated.first})." if repeated

          [file, proofs.map { |proof| [proof.label, proof.declared] }] unless proofs.empty?
        end
        if plan.empty?
          raise DefinitionError, @only ? "이름에 #{@only.inspect}이(가) 들어간 증명이 없습니다." : "실행할 증명이 없습니다."
        end

        plan
      end

      # A proof file names the app's models, and a class that is named is loaded: its
      # body runs. So before a file is read, the test database is emptied, as it is
      # before every proof: what a class body reads then is what it would read in an
      # app started on an empty database - not the rows some test left behind - and
      # the file is read as a test file is, with the test directory on the load path
      # (`require "test_helper"`).
      def start_empty(database)
        database.restore(database.empty)
        %w[test spec].each do |name|
          directory = Rails.root.join(name).to_s
          $LOAD_PATH.unshift(directory) if File.directory?(directory) && !$LOAD_PATH.include?(directory)
        end
      end

      # What the app did to the database while the proof file was read, in words for
      # the report of each of its proofs; nil if it did nothing.
      def loading_note(file, statements)
        internal = [ActiveRecord::Base.schema_migrations_table_name, ActiveRecord::Base.internal_metadata_table_name]
        statements = statements.reject { |sql, _| internal.any? { |table| sql.include?(table) } }
        return nil if statements.empty?

        sql, place = statements.first
        more = statements.size > 1 ? " (그리고 #{statements.size - 1}개 더)" : ""
        "증명 파일(#{relative(file)})을 읽는 동안 - 거기 적힌 클래스가 로드되거나, 파일이 직접 - 데이터베이스의 내용을 읽거나 썼습니다: " \
          "#{sql.length > 160 ? "#{sql[0, 160]}…" : sql}#{" — #{place}" if place}#{more}. 그때는 아직 이 증명의 세계가 시작되기 전이라 " \
          "빈 데이터베이스를 읽은 것입니다. 그 값이 상수나 클래스 변수에 남아 있다면 Proven이 따라가는 상태 밖에 있고, 실제 앱에서는 " \
          "그 클래스가 처음 쓰이는 순간의 데이터로 정해진 뒤 데이터가 바뀌어도 그대로 남습니다. 클래스가 로드될 때가 아니라 쓸 때마다 " \
          "읽도록 고치면 판정할 수 있습니다(증명 파일이 직접 읽는다면 setup이나 블록 안으로 옮기세요)."
      end

      # Returns false if the file had been loaded before (by another proof file, say).
      def load_file(file)
        Proof.loading = file
        Proof.clock_lines = []
        Clock.overhear(file, Proof.clock_lines) { require file }
      rescue ScriptError, StandardError => error
        raise if error.is_a?(Proven::Error)

        frame = error.backtrace_locations&.find { |candidate| candidate.absolute_path == file }
        where = frame ? "#{relative(file)}:#{frame.lineno}" : relative(file)
        raise DefinitionError, "증명 파일을 읽지 못했습니다(#{where}): #{error.class}: #{error.message}"
      ensure
        Proof.loading = nil
        Proof.clock_lines = nil
      end

      def proof_files
        patterns = @paths.empty? ? DEFAULT_GLOBS : @paths
        files = patterns.flat_map do |pattern|
          path = File.expand_path(pattern, Rails.root)
          matched = File.directory?(path) ? Dir[File.join(path, "**/*_proof.rb")] : Dir[path]
          if matched.empty? && !@paths.empty?
            raise DefinitionError,
              File.directory?(path) ? "#{pattern} 아래에 증명 파일(*_proof.rb)이 없습니다." : "증명 파일을 찾지 못했습니다: #{pattern}"
          end
          matched
        end
        raise DefinitionError, "증명 파일을 찾지 못했습니다(찾은 곳: #{patterns.join(", ")})." if files.empty?

        files.map { |file| File.realpath(file) }.uniq.sort
      end

      def relative(path)
        path.to_s.delete_prefix("#{Rails.root}/")
      end
  end
end
