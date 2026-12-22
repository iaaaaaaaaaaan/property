# frozen_string_literal: true

module Proven
  # Loads proof files and runs each proof against the app's test database, which is
  # put back exactly as it was found when the run ends - whatever happens.
  class Runner
    DEFAULT_GLOBS = ["test/proofs/**/*_proof.rb", "spec/proofs/**/*_proof.rb", "proofs/**/*_proof.rb"].freeze

    # Things the developer should be told that are not about any one proof.
    attr_reader :notes

    def initialize(paths: [], budget: {}, only: nil, progress: nil, keep_going: false)
      @keep_going = keep_going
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

      proofs = load_proofs
      instant = Time.now.utc.change(usec: 0)
      database = Database.open
      begin
        database.keep_original
        @notes.concat(database.notes)
        proofs.map do |proof|
          database.settle_schema
          Explorer.new(proof, database: database, instant: instant, budget: @budget, progress: @progress, keep_going: @keep_going).run
        end
      ensure
        without_interruption do
          database.put_back
          database.close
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

      # Everything the given files define is run. A file that defines nothing, or a
      # path that matches nothing, is an error: leaving it out without a word would
      # read as "verified".
      def load_proofs
        files = proof_files
        marks = Proof.descendants.to_h { |proof| [proof, proof.own.mark] }
        loaded = []
        files.each do |file|
          fresh = load_file(file)
          found = false
          Proof.descendants.each do |proof|
            mark = proof.own.mark
            if !marks.key?(proof)
              loaded << proof
              found = true
            elsif marks[proof] != mark
              raise DefinitionError,
                "#{relative(file)}이(가) 다른 파일(#{relative(proof.source_file)})에서 정의한 증명 #{proof.label}에 내용을 더했습니다. " \
                "같은 이름의 증명 클래스가 두 파일에 있지 않은지 확인하세요. 증명 하나는 한 파일에 적어 주세요."
            end
            marks[proof] = mark
          end
          next if found || !fresh

          raise DefinitionError, "#{relative(file)}: 증명이 없습니다(Proven::Proof를 상속한 클래스를 찾지 못했습니다)."
        end

        # A class with nothing to verify is only left out if other proofs build on it.
        proofs = loaded.select { |proof| proof.runnable? || proof.subclasses.empty? }
        proofs = proofs.select { |proof| proof.label.include?(@only) } if @only
        if proofs.empty?
          raise DefinitionError, @only ? "이름에 #{@only.inspect}이(가) 들어간 증명이 없습니다." : "실행할 증명이 없습니다."
        end

        proofs.each { |proof| proof.definition.validate!(proof.label) }
        proofs.sort_by { |proof| [proof.source_file.to_s, proof.source_line.to_i, proof.label] }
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
