# frozen_string_literal: true

require "optparse"

module Proven
  # `proven [options] [files or directories]`, run from the root of a Rails app.
  #
  # Exit status:
  #   0  every property was proved (within its declared world)
  #   1  at least one property has a reproduced counterexample
  #   2  no counterexample, but at least one property could not be decided
  #   3  Proven could not run at all
  class CLI
    EXIT_PROVED = 0
    EXIT_REFUTED = 1
    EXIT_UNKNOWN = 2
    EXIT_ERROR = 3

    def initialize(argv, out: $stdout, err: $stderr)
      @argv = argv.dup
      @out = out
      @err = err
      @budget = {}
      @json = nil
      @only = nil
      @keep_going = false
    end

    def run
      parser.parse!(@argv)
      boot
      results = Runner.new(paths: @argv, budget: @budget, only: @only, progress: progress, keep_going: @keep_going).run
      clear_progress
      report = Report.new(results, color: @out.tty?)
      @out.puts report.text
      File.write(@json, report.json) if @json

      if results.any?(&:refuted?)
        EXIT_REFUTED
      elsif results.any?(&:unknown?)
        EXIT_UNKNOWN
      else
        EXIT_PROVED
      end
    rescue OptionParser::ParseError, Proven::Error => error
      clear_progress
      @err.puts "proven: #{error.message}"
      EXIT_ERROR
    end

    private
      def parser
        OptionParser.new do |options|
          options.banner = "사용법: proven [옵션] [증명 파일이나 디렉터리 ...]"
          options.on("--max-states N", Integer, "상태를 이만큼 본 뒤에는 멈추고 '모름'으로 답합니다") { |value| @budget[:states] = value }
          options.on("--max-seconds N", Float, "이 시간이 지나면 멈추고 '모름'으로 답합니다") { |value| @budget[:seconds] = value }
          options.on("--only NAME", "이름에 NAME이 들어간 증명만 실행합니다") { |value| @only = value }
          options.on("--keep-going", "반례가 나와도 멈추지 않고 세계를 끝까지 탐색합니다") { @keep_going = true }
          options.on("--json FILE", "결과를 JSON으로도 저장합니다") { |value| @json = value }
          options.on("--version", "버전을 보여 줍니다") do
            @out.puts "proven #{VERSION}"
            exit EXIT_PROVED
          end
          options.on("-h", "--help", "도움말") do
            @out.puts options
            exit EXIT_PROVED
          end
        end
      end

      # Proofs run where tests run: in the app's test environment.
      def boot
        ENV["RAILS_ENV"] ||= "test"
        environment = File.expand_path("config/environment.rb", Dir.pwd)
        raise Unsupported, "Rails 앱의 루트에서 실행해 주세요(config/environment.rb가 없습니다)." unless File.exist?(environment)

        require environment
        ActiveRecord::Migration.maintain_test_schema! if Rails.env.test?
      rescue ActiveRecord::PendingMigrationError => error
        raise Unsupported, error.message.strip
      end

      def progress
        return nil unless @err.tty?

        last = 0.0
        lambda do |states:, transitions:, seconds:|
          next if seconds - last < 0.5

          last = seconds
          @progress_shown = true
          @err.print "\r  상태 #{states}개, 실행 #{transitions}번, #{seconds.round}초 …\e[K"
        end
      end

      def clear_progress
        @err.print "\r\e[K" if @progress_shown
      end
  end
end
