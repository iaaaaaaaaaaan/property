# frozen_string_literal: true

module Proven
  # Loads proof files and runs each proof against the app's test database, which is
  # put back exactly as it was found when the run ends - whatever happens.
  class Runner
    DEFAULT_GLOBS = ["test/proofs/**/*_proof.rb", "spec/proofs/**/*_proof.rb", "proofs/**/*_proof.rb"].freeze

    def initialize(paths: [], budget: {}, only: nil, progress: nil, keep_going: false)
      @keep_going = keep_going
      @paths = paths
      @budget = budget
      @only = only
      @progress = progress
    end

    def run
      unless Rails.env.test?
        raise Unsupported, "Proven은 test 환경에서만 실행합니다(지금: #{Rails.env}). 다른 환경의 데이터는 건드리지 않습니다."
      end

      proofs = load_proofs
      instant = Time.now.utc.change(usec: 0)
      database = Database.open
      original = database.snapshot
      begin
        proofs.map do |proof|
          Explorer.new(proof, database: database, instant: instant, budget: @budget, progress: @progress, keep_going: @keep_going).run
        end
      ensure
        database.restore(original)
        database.close
      end
    end

    private
      def load_proofs
        files = proof_files
        raise DefinitionError, "증명 파일을 찾지 못했습니다(찾은 곳: #{(@paths.empty? ? DEFAULT_GLOBS : @paths).join(", ")})." if files.empty?

        files.each { |file| require file }
        proofs = Proof.descendants.select(&:runnable?).select { |proof| files.include?(proof.source_file) }
        proofs = proofs.select { |proof| proof.name.to_s.include?(@only) } if @only
        raise DefinitionError, "실행할 증명이 없습니다." if proofs.empty?

        proofs.sort_by { |proof| [proof.source_file.to_s, proof.name.to_s] }
      end

      def proof_files
        patterns = @paths.empty? ? DEFAULT_GLOBS : @paths
        patterns.flat_map do |pattern|
          path = File.expand_path(pattern, Rails.root)
          if File.directory?(path)
            Dir[File.join(path, "**/*_proof.rb")]
          else
            Dir[path]
          end
        end.map { |file| File.realpath(file) }.uniq.sort
      end
  end
end
