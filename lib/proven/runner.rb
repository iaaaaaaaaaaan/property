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

    # What the app's autoloaders loaded while the block ran - +file+, a proof file,
    # was being read - and what had asked for each: [[name, file of the constant,
    # via, place], ...]. +via+ is the file that was itself being read when it asked
    # (a class of the app in the middle of being loaded, a file the proof file
    # requires), nil if the proof file asked by itself. +place+ is where the asking
    # was done, in words.
    def self.listen_for_loads(file)
      heard = []
      listening = true
      root = "#{Rails.root}/"
      Rails.autoloaders.each do |loader|
        loader.on_load do |name, _value, path|
          next unless listening

          frames = caller_locations(1, 500)
          own = frames.index { |frame| frame.absolute_path == file }
          body = (own ? frames.first(own) : frames).find do |frame|
            label = frame.label.to_s
            label.include?("<class:") || label.include?("<module:") || label.include?("<top (required)>")
          end
          asked = body || (own && frames[own])
          place = asked && "#{(asked.absolute_path || asked.path).to_s.delete_prefix(root)}:#{asked.lineno}"
          heard << [name, path, body&.absolute_path, place]
        end
      end
      yield
      heard
    ensure
      listening = false
    end

    # Things the developer should be told that are not about any one proof.
    attr_reader :notes

    # +boot+: what the app did to the database while it booted, if anything (see CLI).
    # +boot_draw+: the number it drew at random while it booted, if it drew one.
    # +boot_clock+: where the app read the clock while it booted.
    # +boot_thread+: the thread it started while it booted, if it started one.
    # +boot_ractor+: the Ractor it started while it booted, if it started one.
    def initialize(paths: [], budget: {}, only: nil, progress: nil, keep_going: false, boot: nil, boot_draw: nil, boot_clock: [],
                   boot_thread: nil, boot_ractor: nil)
      @keep_going = keep_going
      @boot = boot
      @boot_draw = boot_draw
      @boot_clock = boot_clock
      @boot_thread = boot_thread
      @boot_ractor = boot_ractor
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
        loads = []
        statements = nil
        heard = nil
        ractors = []
        draws = Chance.overhear do
          Runtime.ractors_started(ractors) { heard = Runner.listen_for_loads(file) { statements = Runner.listen_for_rows { load_file(file, loads) } } }
        end
        heed_loads(file, heard)
        # (This process was forked with one thread. Whatever else runs here now was
        # started while the file was read.)
        started, = Runtime.strangers(Rails.root.to_s)
        # What happened before any world began, and is the same in every process: no
        # proof of this file can be judged after it.
        before = [
          @boot || loading_note(file, statements), @boot_draw, drawing_note(file, draws), @boot_thread || thread_note(file, started),
          @boot_ractor || ractor_note(file, ractors)
        ].compact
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
            proof, database: database, instant: instant, budget: @budget, progress: @progress, keep_going: @keep_going, boot: before,
            load_clock: @boot_clock + loads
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
          fresh = nil
          heard = Runner.listen_for_loads(file) { fresh = load_file(file) }
          heed_loads(file, heard)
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

      # In the test environment an app loads a class when it is first used, and what
      # is loaded by then can make a difference to what it does (see
      # Explorer#audit_loads). A proof file that is read is no part of the app. What
      # it has loaded while it is read is there in every process that is started
      # afterwards, from the very beginning - also in the ones that are to show
      # what the app does when it has only just been started.
      #
      # One kind of loading cannot be done without: an argument that takes records
      # names its model (order: Order), and whatever that model's class body names
      # comes with it. That much is a premise of every proof (the README says so).
      # Anything else is refused, with the way to write it instead: a value written
      # out, or a lambda, which is only run when the steps of a state are listed.
      #
      # +heard+: see Runner.listen_for_loads. (When all the files are read together
      # a class is heard only where it is first named; each file is read alone
      # again before its proofs are run, and heard in full then.)
      def heed_loads(file, heard)
        files = heard.to_h { |_name, path, *| [path, true] }
        models = Proof.all.flat_map do |proof|
          proof.definition.actions.flat_map { |action| action.domains.values.filter_map(&:record_class) }
        end.filter_map(&:name).uniq
        heard.each do |name, _path, via, place|
          next if via && files[via] # a class that was being loaded asked for it, and answers for it
          next if models.any? { |model| model == name || model.start_with?("#{name}::") }

          common = "test 환경의 앱은 클래스를 처음 쓸 때 로드합니다. 증명 파일을 읽으면서 로드된 클래스는 Proven이 띄우는 모든 프로세스에 " \
            "처음부터 들어 있게 되고, 그러면 '지금 로드된 클래스'에 따라 달라지는 앱(subclasses, descendants, 클래스가 로드되면서 스스로 " \
            "등록하는 목록)을 막 시작한 앱과 다르게 보게 됩니다."
          if via
            raise DefinitionError,
              "#{place}: 증명 파일(#{relative(file)})이 읽어 들인 이 파일에서 앱의 클래스 #{name}이(가) 로드됐습니다. #{common} " \
              "그 줄을 메서드나 블록 안으로 옮기거나, 증명 파일이 이 파일을 require 하지 않게 해 주세요."
          end
          if place && inherits?(place)
            raise DefinitionError,
              "#{place}: 증명 파일 안에서 앱의 클래스 #{name}을(를) 물려받는 클래스를 정의했습니다. 그러면 #{name}이(가) 증명 파일을 읽는 " \
              "동안 로드됩니다. #{common} 그 클래스를 앱 안(app/ 아래)에 두면 앱이 처음 쓸 때 로드합니다. 증명에서만 쓰는 클래스라면 앱의 " \
              "클래스 대신 프레임워크의 클래스를 물려받게 해 주세요(예: ApplicationJob 대신 ActiveJob::Base)."
          end
          raise DefinitionError,
            "#{place || relative(file)}: 증명 파일을 읽는 동안 앱의 클래스 #{name}이(가) 로드됐습니다. #{common} " \
            "값을 그대로 적거나(예: quantity: 1..3), 지금 적은 식을 그대로 -> { } 안에 넣어 걸음을 고를 때 읽게 해 주세요" \
            "(예: quantity: -> { 1..Rule::LIMIT }). 인자에 모델을 적는 것(order: Order)과, setup·action·always 같은 블록 안에서 " \
            "쓰는 것은 괜찮습니다."
        end
      end

      # Is the line at +place+ ("path:line") the head of a class definition that
      # names what the class inherits from?
      def inherits?(place)
        path, _, line = place.rpartition(":")
        path = Rails.root.join(path).to_s unless File.exist?(path)
        File.exist?(path) && File.foreach(path).lazy.drop(line.to_i - 1).first.to_s.match?(/\A\s*class\s+[\w:]+\s*<\s*[\w:]/)
      rescue SystemCallError, ArgumentError
        false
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

      # A number that was drawn at random while the proof file was read, in words for
      # the report of each of its proofs; nil if none was. (By the file itself, by
      # what it requires - a test_helper - or by a class it had loaded.)
      def drawing_note(file, draws)
        return nil if draws.empty?

        if (seeded = draws.find { |what, _| what.end_with?("srand") })
          return "증명 파일(#{relative(file)})을 읽는 동안 srand로 Ruby의 무작위 생성기에 씨앗을 주었습니다(#{seeded[0]} — #{seeded[1]}). " \
                 "증명은 이 프로세스에서 갈라져 나온(fork) 프로세스들에서 실행되는데, Ruby는 갈라져 나온 프로세스의 생성기에 새 씨앗을 줍니다: " \
                 "그 씨앗은 증명이 실행될 때 남아 있지 않습니다. 씨앗이 정해져 있다고 믿고 쓴 증명일 수 있어서, 여기서 나온 결과는 증명으로도 " \
                 "반례로도 삼지 않습니다. 정해진 수열이 필요한 곳에서는 그 자리에서 씨앗을 주어 만든 생성기를 쓰세요(Random.new(42).rand(6))."
        end

        what, place = draws.first
        more = draws.size > 1 ? " (그리고 #{draws.size - 1}번 더)" : ""
        "증명 파일(#{relative(file)})을 읽는 동안 무작위로 수를 뽑았습니다(#{what} — #{place})#{more}. 그 수는 실행할 때마다 다릅니다: 증명이 " \
          "무엇을 확인하는지, 또는 그 수를 간직한 앱이 무엇을 하는지가 실행마다 달라지므로, 여기서 나온 결과는 증명으로도 반례로도 삼지 " \
          "않습니다. 값을 직접 적거나(예: amount: [1, 2, 3]) 행동의 인자로 받게 하세요."
      end

      # A thread that was started while the proof file was read (by the file, by
      # what it requires - a test_helper - or by a class it had loaded), in words for
      # the report of each of its proofs; nil if none was. The worlds are run in
      # processes forked from this one, where that thread is not.
      def thread_note(file, places)
        return nil if places.empty?

        more = places.size > 1 ? " (그리고 #{places.size - 1}곳 더)" : ""
        "증명 파일(#{relative(file)})을 읽는 동안 스레드를 시작했습니다(#{relative(places.first)})#{more}. Proven은 여기서 갈라져 나온(fork) " \
          "프로세스들에서 걸음을 실행하는데, 거기에는 그 스레드가 없습니다: 그 스레드가 하던 일은 여기서 일어나지 않았습니다. 그 스레드가 " \
          "있다 해도, 스레드가 하는 일은 걸음 사이 어디에서든 일어날 수 있어서 Proven이 따라가지 못합니다. 그래서 여기서 나온 결과는 " \
          "증명으로도 반례로도 삼지 않습니다. 나중에 할 일을 Active Job으로 큐에 넣으면(perform_later) '나중에 실행되는 걸음'으로 " \
          "확인할 수 있습니다."
      end

      # A Ractor that was started while the proof file was read, in words for the
      # report of each of its proofs; nil if none was (see Runtime.ractors_started).
      def ractor_note(file, places)
        return nil if places.empty?

        "증명 파일(#{relative(file)})을 읽는 동안 Ractor를 시작했습니다(#{relative(places.first)}). Ractor 안에서 읽는 시각은 운영체제의 " \
          "시계이고, 거기서 뽑는 무작위 수는 Proven에 들리지 않습니다. 걸음을 실행하는 프로세스(여기서 갈라져 나온 것)에는 그 Ractor가 " \
          "없습니다. 그래서 여기서 나온 결과는 증명으로도 반례로도 삼지 않습니다."
      end

      # Returns false if the file had been loaded before (by another proof file, say).
      # (+loads+: where classes of the app read the clock while the file had them loaded.)
      def load_file(file, loads = [])
        Proven.proof_files[file] = true
        Proof.loading = file
        Proof.clock_lines = []
        Clock.overhear(file, Proof.clock_lines, loads) { require file }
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
