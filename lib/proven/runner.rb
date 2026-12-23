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
        plan = Child.run("증명 파일 읽기", database: database) { survey(files) }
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
        load_file(file)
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
            proof, database: database, instant: instant, budget: @budget, progress: @progress, keep_going: @keep_going, boot: @boot
          ).run
        end
      end

      # Which proofs each file holds: [[file, [labels]], ...]. Everything the given
      # files define is run. A file that defines nothing, or a path that matches
      # nothing, is an error: leaving it out without a word would read as "verified".
      def survey(files)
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

      # Returns false if the file had been loaded before (by another proof file, say).
      def load_file(file)
        Proof.loading = file
        require file
      rescue ScriptError, StandardError => error
        raise if error.is_a?(Proven::Error)

        frame = error.backtrace_locations&.find { |candidate| candidate.absolute_path == file }
        where = frame ? "#{relative(file)}:#{frame.lineno}" : relative(file)
        raise DefinitionError, "증명 파일을 읽지 못했습니다(#{where}): #{error.class}: #{error.message}"
      ensure
        Proof.loading = nil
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
