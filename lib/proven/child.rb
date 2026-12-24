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
  #
  # A child may start children of its own. The process at the top must not put the
  # database back while any of them still lives - one that is in the middle of a
  # step would write after that. Stopping its own child does not stop the ones
  # further down; those leave by themselves once their parent is gone (see work),
  # which takes a moment. So the top process holds the reading end of a pipe whose
  # writing end every process below it keeps open for as long as it lives, and
  # waits for that pipe to close.
  module Child
    SIGNALS = %w[INT TERM HUP].freeze
    # How long the top process waits for everything below it to be gone.
    PATIENCE = 10.0

    class << self
      # True once processes started for a piece of work could not be seen to end.
      # The database may then still be written to after it was put back.
      attr_reader :lingering
    end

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
      # Only the top process counts heads; what it starts carries the pipe on.
      census, presence = IO.pipe unless @presence
      $stdout.flush
      $stderr.flush
      # A database connection must not be carried across a fork.
      database.suspend
      ActiveRecord::Base.connection_handler.clear_all_connections!(:all)

      pid = Process.fork do
        reader.close
        lifeline.close
        census&.close
        @presence ||= presence # held, never written to, by this process and all it starts
        work(writer, parent_gone) { yield }
      ensure
        exit!(1)
      end
      writer.close
      parent_gone.close
      presence&.close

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
      [reader, writer, parent_gone, lifeline, presence].each { |io| io.close if io && !io.closed? }
      stop(pid) if pid
      wait_for_all(census) if census
    end

    # Yields in a child forked from a process that is in the middle of an
    # execution of the app, and returns what the block returned - or nil, if the
    # child did not come back with it: the block was refused (an error of
    # Proven's own), it took longer than +patience+ seconds, the process died.
    #
    # Unlike run, this touches nothing of the process that asks. Its connections
    # to the database stay open, and the execution goes on with them once the
    # child is gone: closing them and opening new ones would be something the
    # app's process never went through. The child does not use what it inherits
    # of them. sqlite3 lets go of every connection it inherited as the child
    # begins, without closing it (and says so on the error stream - which is
    # pointed elsewhere for that moment); Active Record forgets its pool; the
    # engine's own are dropped. What the child needs it opens for itself. It is
    # there to look, and it is gone before the execution takes its next step.
    def self.aside(database:, patience:)
      reader, writer = IO.pipe
      reader.binmode
      writer.binmode
      parent_gone, lifeline = IO.pipe
      $stdout.flush
      $stderr.flush
      errors = $stderr
      quiet = File.open(File::NULL, "w")
      pid =
        begin
          $stderr = quiet
          Process.fork do
            $stderr = errors
            quiet.close
            reader.close
            lifeline.close
            database.let_go
            ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
            work(writer, parent_gone) { yield }
          ensure
            exit!(1)
          end
        ensure
          $stderr = errors
          quiet.close
        end
      writer.close
      parent_gone.close

      payload =
        if IO.select([reader], nil, nil, patience)
          begin
            Marshal.load(reader)
          rescue EOFError, ArgumentError, TypeError
            nil
          end
        end
      if payload&.first == :crashed
        frames = Array(payload[3]).map { |frame| "\n    #{frame}" }.join
        raise EngineError, "걸음이 이 실행의 세계에서도 나오는지 확인하다가 실패했습니다. 판정은 없습니다.\n  #{payload[1]}: #{payload[2]}#{frames}"
      end
      payload&.first == :ok ? payload[1] : nil
    ensure
      [reader, writer, parent_gone, lifeline].each { |io| io.close if io && !io.closed? }
      stop(pid) if pid
    end

    # Returns once no process that was started below this one is left, or sets
    # +lingering+ if that could not be seen within PATIENCE (or the wait was cut
    # short by another signal).
    def self.wait_for_all(census)
      gone = false
      gone = !IO.select([census], nil, nil, PATIENCE).nil?
    ensure
      @lingering = true unless gone
      census.close unless census.closed?
    end
    private_class_method :wait_for_all

    def self.work(writer, parent_gone)
      # The parent puts the database back; a child has nothing to tidy up. Leaving
      # at once also means no code of the app can catch the signal and carry on.
      SIGNALS.each { |signal| Signal.trap(signal) { exit!(1) } }
      Thread.new do
        Thread.current.name = "proven lifeline"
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
