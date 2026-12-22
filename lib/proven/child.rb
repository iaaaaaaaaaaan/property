# frozen_string_literal: true

module Proven
  # Runs a piece of work in a process of its own.
  #
  # The process that started Proven boots the app, loads the proof files, and from
  # then on runs none of the app's code. Every piece of work that does - exploring
  # a proof's world, running everything a second time, running a counterexample
  # from an empty database - is done by a child forked from that untouched process.
  # So each of them starts from the same place: an app that has just booted.
  # Whatever a piece of work leaves behind in memory (a memoized value, a cache, a
  # changed setting) dies with its process and cannot reach the next one.
  #
  # The parent keeps what must survive anything: the copy of the test database as
  # it was found, and the duty to put it back.
  module Child
    SIGNALS = %w[INT TERM HUP].freeze

    # Yields in a forked child and returns what the block returned (anything that
    # Marshal can carry). An error of Proven's own is raised again here.
    def self.run(what, database:)
      unless Process.respond_to?(:fork)
        raise Unsupported, "이 플랫폼에서는 프로세스를 fork할 수 없어 Proven을 실행할 수 없습니다."
      end

      reader, writer = IO.pipe
      reader.binmode
      writer.binmode
      parent_gone, lifeline = IO.pipe
      $stdout.flush
      $stderr.flush
      # A database connection must not be carried across a fork.
      database.suspend
      ActiveRecord::Base.connection_handler.clear_all_connections!(:all)

      pid = Process.fork do
        reader.close
        lifeline.close
        work(writer, parent_gone) { yield }
      ensure
        exit!(1)
      end
      writer.close
      parent_gone.close

      payload =
        begin
          Marshal.load(reader)
        rescue EOFError, ArgumentError, TypeError
          nil
        end
      _, status = Process.wait2(pid)
      pid = nil
      receive(what, payload, status)
    ensure
      [reader, writer, parent_gone, lifeline].each { |io| io.close if io && !io.closed? }
      stop(pid) if pid
    end

    def self.work(writer, parent_gone)
      # The parent puts the database back; a child has nothing to tidy up. Leaving
      # at once also means no code of the app can catch the signal and carry on.
      SIGNALS.each { |signal| Signal.trap(signal) { exit!(1) } }
      Thread.new do
        Thread.current.report_on_exception = false
        parent_gone.read # returns when the parent is no more
        exit!(1)
      end

      payload =
        begin
          [:ok, yield]
        rescue Proven::Error => error
          [:refused, error.class.name, error.message]
        rescue Exception => error # rubocop:disable Lint/RescueException
          [:crashed, error.class.name, error.message, (error.backtrace || []).first(8)]
        end
      dumped =
        begin
          Marshal.dump(payload)
        rescue StandardError => error
          Marshal.dump([:crashed, error.class.name, "결과를 넘겨줄 수 없었습니다: #{error.message}", []])
        end
      writer.write(dumped)
      writer.close
      $stdout.flush
      $stderr.flush
      exit!(0)
    end
    private_class_method :work

    def self.receive(what, payload, status)
      case payload&.first
      when :ok then payload[1]
      when :refused
        error = payload[1].to_s.split("::").reduce(Object) { |scope, name| scope.const_get(name) }
        raise error, payload[2]
      when :crashed
        frames = Array(payload[3]).map { |frame| "\n    #{frame}" }.join
        raise EngineError, "'#{what}' 단계에서 실패했습니다. 판정은 없습니다.\n  #{payload[1]}: #{payload[2]}#{frames}"
      else
        how = status.signaled? ? "신호 #{status.termsig}" : "종료 상태 #{status.exitstatus}"
        raise EngineError,
          "'#{what}' 단계를 맡은 프로세스가 결과를 돌려주지 않고 끝났습니다(#{how}). " \
          "앱이나 증명의 코드가 프로세스를 끝냈을 수 있습니다(exit!, 메모리 부족 등). 판정은 없습니다."
      end
    end
    private_class_method :receive

    def self.stop(pid)
      Process.kill("KILL", pid)
    rescue Errno::ESRCH
      nil
    ensure
      begin
        Process.wait(pid)
      rescue Errno::ECHILD
        nil
      end
    end
    private_class_method :stop
  end
end
