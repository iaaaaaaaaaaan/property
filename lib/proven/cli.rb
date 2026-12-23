# frozen_string_literal: true

require "optparse"

module Proven
  # `proven [options] [files or directories]`, run from the root of a Rails app.
  #
  # Exit status:
  #   0  every property was proved (within its declared world)
  #   1  at least one property has a reproduced counterexample
  #   2  no counterexample, but something could not be decided
  #   3  Proven could not run at all, or could not finish
  # Whatever goes wrong, the status is never 0 or 1 unless a report said so.
  class CLI
    EXIT_PROVED = 0
    EXIT_REFUTED = 1
    EXIT_UNKNOWN = 2
    EXIT_ERROR = 3
    EXIT_INTERRUPTED = 130

    def initialize(argv, out: $stdout, err: $stderr)
      @argv = argv.dup
      @out = out
      @err = err
      @budget = {}
      @json = nil
      @only = nil
      @keep_going = false
      @show = nil
    end

    def run
      options = parser
      options.parse!(@argv)
      case @show
      when :help then return say(options.to_s)
      when :version then return say("proven #{VERSION}")
      end

      prepare_json
      boot
      runner = Runner.new(
        paths: @argv, budget: @budget, only: @only, progress: progress, keep_going: @keep_going, boot: boot_note
      )
      results = runner.run
      clear_progress
      report = Report.new(results, color: @out.tty?, notes: runner.notes)
      json = report.json if @json
      @out.puts report.text
      File.write(@json, json) if @json

      if results.any?(&:refuted?)
        EXIT_REFUTED
      elsif results.any?(&:unknown?)
        EXIT_UNKNOWN
      else
        EXIT_PROVED
      end
    rescue OptionParser::ParseError, Proven::Error => error
      failed(error.message)
    rescue Interrupt
      clear_progress
      @err.puts "proven: 중단했습니다. 판정은 없습니다. 테스트 DB는 실행 전 내용으로 되돌렸습니다."
      EXIT_INTERRUPTED
    rescue SystemExit
      failed("앱이나 증명 파일이 exit을 불러서 실행이 중간에 끝났습니다. 판정은 없습니다.")
    rescue Exception => error # rubocop:disable Lint/RescueException
      raise if error.is_a?(SignalException) || error.is_a?(NoMemoryError)

      frames = (error.backtrace || []).first(6).map { |frame| "    #{frame}" }
      failed(["실행하지 못했습니다. 판정은 없습니다.", "  #{error.class}: #{error.message}", *frames].join("\n"))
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
          options.on("--version", "버전을 보여 줍니다") { @show = :version }
          options.on("-h", "--help", "도움말") { @show = :help }
        end
      end

      def say(text)
        @out.puts text
        EXIT_PROVED
      end

      def failed(message)
        clear_progress
        @err.puts "proven: #{message}"
        EXIT_ERROR
      end

      # A result file from an earlier run must not be taken for this run's.
      def prepare_json
        return unless @json

        @json = File.expand_path(@json)
        directory = File.dirname(@json)
        unless File.directory?(directory) && File.writable?(directory) && !File.directory?(@json)
          raise Unsupported, "--json: #{@json}에 쓸 수 없습니다."
        end

        File.delete(@json) if File.exist?(@json)
      end

      # Proofs run where tests run: in the app's test environment. Any other
      # environment is not even booted: booting alone connects to its database and
      # runs its initializers.
      def boot
        ENV["RAILS_ENV"] ||= "test"
        unless ENV["RAILS_ENV"] == "test"
          raise Unsupported,
            "Proven은 test 환경에서만 실행합니다(지금: RAILS_ENV=#{ENV["RAILS_ENV"]}). 다른 환경은 부팅하지도, 그 데이터를 건드리지도 않습니다."
        end

        environment = File.expand_path("config/environment.rb", Dir.pwd)
        raise Unsupported, "Rails 앱의 루트에서 실행해 주세요(config/environment.rb가 없습니다)." unless File.exist?(environment)

        watch_boot { require environment }
        ActiveRecord::Migration.maintain_test_schema! if Rails.env.test?
        keep_tests_from_running
      rescue ActiveRecord::PendingMigrationError => error
        raise Unsupported, error.message.strip
      end

      # Listens to the SQL the app runs while it boots: its initializers, and with
      # eager loading the body of every class. Rows read then were read from the
      # test database as it was found, which is no state of any proof, and what was
      # made of them stays in the process where no state holds it.
      #
      # The app is loaded in the two steps every `rails` command takes - the
      # application first, then its environment - because only between the two is
      # there something to listen to.
      def watch_boot
        @boot_statements = []
        application = File.expand_path("config/application.rb", Dir.pwd)
        require File.realpath(application) if File.exist?(application)
        return yield unless defined?(ActiveSupport::Notifications)

        root = "#{Dir.pwd}/"
        listener = ActiveSupport::Notifications.subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
          next if %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] || @boot_statements.size >= 20

          place = caller_locations.find { |frame| frame.path.start_with?(root) && !frame.path.include?("/vendor/") }
          @boot_statements << [payload[:sql].to_s, place && "#{place.path.delete_prefix(root)}:#{place.lineno}"]
        end
        begin
          yield
        ensure
          ActiveSupport::Notifications.unsubscribe(listener)
        end
      end

      # What the app did to the database while it booted, for the report of every
      # proof; nil if it did nothing. (Rails' own bookkeeping is not the app's doing.)
      def boot_note
        internal = [ActiveRecord::Base.schema_migrations_table_name, ActiveRecord::Base.internal_metadata_table_name]
        statements = @boot_statements.to_a.reject { |sql, _| internal.any? { |table| sql.include?(table) } }
        return nil if statements.empty?

        sql, place = statements.first
        more = statements.size > 1 ? " (그리고 #{statements.size - 1}개 더)" : ""
        "앱이 부팅하는 동안(초기화 코드를 실행하거나 클래스를 읽어 들이면서) 데이터베이스의 내용을 읽거나 썼습니다: " \
          "#{sql.length > 160 ? "#{sql[0, 160]}…" : sql}#{" — #{place}" if place}#{more}. 그때 읽은 것은 테스트 DB에 원래 있던 내용이고 " \
          "이 증명의 세계(빈 데이터베이스에서 setup이 만든 상태)에는 없는 것입니다. 그 값이 상수나 클래스 변수에 남아 있다면 Proven이 " \
          "따라가는 상태 밖에 있고, 실제 앱에서도 데이터가 바뀐 뒤에 옛 값 그대로 남습니다. 부팅할 때가 아니라 쓸 때마다 읽도록 고치면 " \
          "판정할 수 있습니다."
      end

      # A proof file may begin with `require "test_helper"`, as a test would. That
      # arms Minitest to run the app's tests when this process ends - with Proven's
      # command line. Nothing here is a test run.
      def keep_tests_from_running
        require "minitest"
        return unless Minitest.class_variable_defined?(:@@installed_at_exit)

        Minitest.class_variable_set(:@@installed_at_exit, true)
      end

      def progress
        return nil unless @err.tty?

        last = 0.0
        lambda do |states:, transitions:, seconds:|
          next if seconds - last < 0.5

          last = seconds
          @err.print "\r  상태 #{states}개, 실행 #{transitions}번, #{seconds.round}초 …\e[K"
        end
      end

      # The progress line is written by the processes that do the work, so whether
      # one was written is not known here. Clearing an empty line shows nothing.
      def clear_progress
        @err.print "\r\e[K" if @err.tty?
      end
  end
end
