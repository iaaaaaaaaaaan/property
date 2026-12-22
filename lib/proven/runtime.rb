# frozen_string_literal: true

require "securerandom"

module Proven
  # Runs the blocks of one proof against the real app: setup, actions, and checks.
  # Every block runs the way Rails runs the body of a test - wrapped the same way,
  # on a fresh instance of the proof class - but with its own real commits.
  #
  # It also keeps the one part of the world that does not live in the database:
  # the jobs the app has put on its queue and that no worker has picked up yet.
  class Runtime
    # A step the developer declared: an action with one choice of arguments.
    Step = Struct.new(:action, :args) do
      def to_s
        "#{action}(#{args.map { |name, value| "#{name}: #{Values.show(value)}" }.join(", ")})"
      end

      def label
        action
      end

      def recipe
        { "action" => action.to_s, "args" => args.transform_keys(&:to_s) }
      end
    end

    # A step nobody declared but the app set in motion: a worker picks up one of
    # the waiting jobs and runs it. +job+ is the job without its random id.
    JobStep = Struct.new(:job) do
      def to_s
        arguments = Array(job["arguments"]).map { |argument| Values.show_job_argument(argument) }.join(", ")
        "(작업) #{job["job_class"]}(#{arguments})"
      end

      def label
        :"(작업) #{job["job_class"]}"
      end

      def recipe
        { "job" => job["job_class"], "arguments" => job["arguments"], "scheduled_at" => job["scheduled_at"] }
      end
    end

    # A job waiting on the queue. +shape+ is everything about it except the ids that
    # are drawn at random; two jobs of the same shape are interchangeable.
    Waiting = Struct.new(:shape, :data)

    # How one step ended:
    #   :ok       the block ran to its end
    #   :failed   an assertion inside the action did not hold
    #   :raised   any other exception got out
    #   :missing  the step could not be taken at all (the job is not on the queue,
    #             or a record it was to be given does not exist)
    # After :failed and :raised the block was cut short, so the state it left
    # behind is not a state the app was shown to reach on its own.
    Outcome = Struct.new(:kind, :error, :message, :location, :assertions) do
      def signature
        [kind, error, message]
      end

      def completed?
        kind == :ok
      end
    end

    # A check block's answer. status is :true, :false, or :error (no answer).
    Check = Struct.new(:status, :message, :location)

    RANDOM_JOB_KEYS = %w[job_id provider_job_id].freeze

    # SQL that asks the database for a random value, and SQL that makes storage
    # belonging to one connection only. Neither can be followed.
    CHANCE = /\b(?:random|randomblob)\s*\(/i
    ELSEWHERE = /\A\s*ATTACH\b|\bCREATE\s+TEMP(?:ORARY)?\b/i

    class << self
      attr_accessor :current
    end

    # +unseen+: what the app did that Proven cannot follow, with the SQL that did
    # it ({ database_clock: "SELECT ...", ... }).
    attr_reader :proof, :clock, :waiting, :unexplorable_jobs, :unseen, :busy_since, :busy_with

    def initialize(proof, database:, clock:)
      @proof = proof
      @definition = proof.definition
      @database = database
      @clock = clock
      @variables = {}
      @waiting = []
      @queues = []
      @noted = []
      @unexplorable_jobs = Hash.new(0)
      @unseen = {}
      @failures = [Minitest::Assertion]
      @failures << RSpec::Expectations::ExpectationNotMetError if defined?(RSpec::Expectations::ExpectationNotMetError)
    end

    # Empties the database and the queue, sets the clock, and runs the setup blocks.
    def start(instant)
      @database.restore(@database.empty)
      @clock.set(instant)
      @waiting = []
      instance = @proof.new
      unit("setup") { @definition.setups.each { |block| instance.instance_exec(&block) } }
      raise @noted.first if @noted.any? # an assertion failed in setup and was swallowed

      @waiting.concat(@arrived)
      @variables = setup_variables(instance)
    end

    def variables
      @variables
    end

    def waiting=(jobs)
      @waiting = jobs.dup
    end

    # The queue as part of the state: which jobs wait, not in which order they came.
    def waiting_key
      @waiting.map { |job| Marshal.dump(job.shape) }.sort
    end

    # Every step that can be taken from the current state: each action with each
    # choice of arguments, and each waiting job.
    def steps
      instance = context
      declared, disturbed = look("행동의 인자 고르기") do
        @definition.actions.flat_map do |action|
          combinations = action.domains.reduce([{}]) do |chosen, (name, domain)|
            chosen.flat_map { |bound| domain.values(instance, bound).map { |value| bound.merge(name => value) } }
          end
          combinations.map { |args| Step.new(action.name, args) }
        end
      end
      raise DefinitionError, "행동의 인자를 고르는 블록은 읽기만 해야 하는데 #{disturbed}." if disturbed

      declared + @waiting.map(&:shape).uniq.map { |shape| JobStep.new(shape) }
    end

    # Takes one step. With +fresh_job_id+, a job is run under a newly drawn id, so
    # that a job whose effect depends on its id shows up as unrepeatable.
    def perform(step, fresh_job_id: false)
      return work(step, fresh_job_id) if step.is_a?(JobStep)

      action = @definition.action(step.action)
      instance = context
      gone = nil
      args = step.args.transform_values { |encoded| Values.decode(encoded) { |record| gone ||= record } }
      if gone
        return Outcome.new(:missing, nil, "#{gone["record"]}##{gone["id"]}이(가) 이 상태에는 없습니다", nil, 0)
      end

      finish(step.to_s, instance.method(:assertions), action.block) { call(instance, action.block, args) }
    end

    # Evaluates a check block (always / sometimes / bound). The block may only look:
    # if it writes, enqueues or moves the clock, there is no answer. Its answer is
    # true or false and nothing else - a truthy relation or a count is no answer.
    def check(property)
      instance = context
      where = block_location(property.block)
      value, disturbed = look(property.description) { instance.instance_exec(&property.block) }
      return Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{disturbed}.", where) if disturbed

      if (failure = @noted.first)
        return Check.new(:error,
          "단언이 실패했는데도(#{failure.message.to_s.lines.first.to_s.strip}) 블록이 끝까지 실행되었습니다. " \
          "실패를 삼키는 rescue나 다른 스레드가 있으면 블록의 답을 믿을 수 없습니다.", where)
      end

      case value
      when true then Check.new(:true)
      when false then Check.new(:false, "블록이 false를 돌려주었습니다")
      else Check.new(:error, not_an_answer(value), where)
      end
    rescue Proven::Error
      raise
    rescue Minitest::Skip
      Check.new(:error, "확인 블록 안에서는 skip을 쓸 수 없습니다. 참인지 거짓인지를 돌려주세요.", where)
    rescue *@failures => failure
      return Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where) if @disturbed

      Check.new(:false, failure.message, location(failure, property.block))
    rescue Exception => error # rubocop:disable Lint/RescueException
      raise if passes_through?(error)
      return Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where) if @disturbed

      Check.new(:error, "확인 블록이 예외로 끝났습니다: #{error.class}: #{error.message}", location(error, property.block))
    end

    # Runs +path+ from an empty database, one step after another, with nothing
    # restored behind the app's back. This is what "reproduced" means.
    def replay(instant, path)
      start(instant)
      previous = @database.snapshot
      path.map do |step|
        before = @clock.reading
        outcome = perform(step)
        current = @database.snapshot
        shown = Verdict::Step.new(step, outcome, @database.changes(previous, current), @clock.reading - before)
        previous = current
        shown
      end
    end

    # Listens, for as long as the block runs, to two things the app announces by
    # itself (Active Support notifications; nothing in the app is touched).
    #
    # Jobs. In the test environment Rails gives jobs to its test adapter, which
    # keeps them without running them. Those are taken from there after every
    # block and become part of the state. A job handed to any other adapter is out
    # of reach (it ran at once, or went to a real queue), and is only counted.
    #
    # SQL. Some statements make the result depend on something Proven neither
    # holds still nor sees: the database's own clock, its random numbers, storage
    # that belongs to one connection. They are remembered, and no proof is claimed.
    def watch
      subscribers = %w[enqueue.active_job enqueue_at.active_job enqueue_all.active_job].map do |event|
        ActiveSupport::Notifications.subscribe(event) do |_name, _start, _finish, _id, payload|
          adapter = payload[:adapter]
          if test_queue?(adapter)
            @queues << adapter unless @queues.any? { |queue| queue.equal?(adapter) }
          else
            @unexplorable_jobs[adapter.class.name] += 1
          end
        end
      end
      clock_defaults = @database.clock_defaults
      # An app runs the same few statements over and over; each text is judged once.
      judged = {}
      subscribers << ActiveSupport::Notifications.subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
        next if payload[:name] == "SCHEMA"

        sql = payload[:sql].to_s
        judged.clear if judged.size > 10_000
        kind = judged.fetch(sql) do
          judged[sql] =
            if sql.match?(Store::Sqlite::CLOCK) || fills_in_time?(sql, clock_defaults) then :database_clock
            elsif sql.match?(CHANCE) then :database_chance
            elsif sql.match?(ELSEWHERE) then :connection_storage
            end
        end
        @unseen[kind] ||= sql if kind
      end
      remember_default_queue
      # See look: a write that Rails refuses inside a check block is noticed at the
      # moment the refusal is raised. (Switched on once; switching a trace on and
      # off around every check costs more than the checks do.)
      @refusals = TracePoint.new(:raise) do |point|
        @refused ||= point.raised_exception if @looking && point.raised_exception.is_a?(ActiveRecord::ReadOnlyError)
      end
      @refusals.enable
      yield
    ensure
      @refusals&.disable
      subscribers&.each { |subscriber| ActiveSupport::Notifications.unsubscribe(subscriber) }
    end

    # True once the run has done something that rules out a proof.
    def troubled?
      @unseen.any? || @unexplorable_jobs.any?
    end

    # Called by Proof#assert. An assertion that failed counts even if something
    # (a broad rescue, another thread) kept it from ending the block.
    def note_failure(failure)
      @noted << failure
    end

    def failures_noted
      @noted.size
    end

    def forget_failures_since(mark)
      @noted.slice!(mark..)
    end

    # exit, a failed require, endless recursion: each ends a block as surely as any
    # exception, and none of them may end Proven. Signals and Proven's own errors may.
    def self.passes_through?(error)
      error.is_a?(SignalException) || error.is_a?(NoMemoryError) || error.is_a?(Proven::Error)
    end

    private
      def context
        instance = @proof.new
        @variables.each do |name, encoded|
          value = Values.decode(encoded) do |gone|
            raise DefinitionError,
              "setup에서 #{name}에 담아 둔 #{gone["record"]}##{gone["id"]}이(가) 이 상태에는 없습니다. " \
              "행동이 지울 수 있는 레코드는 setup 변수에 담지 말고, 블록 안에서 그때그때 찾아 쓰세요(예: User.find_by(name: \"alice\"))."
          end
          instance.instance_variable_set(name, value)
        end
        instance
      end

      # What setup left on its instance is handed to every later block. A name that
      # Rails' test helpers use for themselves would silently not arrive.
      def setup_variables(instance)
        Proof::FRAMEWORK_VARIABLES.each do |name, kind|
          next unless instance.instance_variable_defined?(name)

          value = instance.instance_variable_get(name)
          next if value.nil? || (kind && Object.const_defined?(kind) && value.is_a?(Object.const_get(kind)))

          raise DefinitionError,
            "setup이 #{name}에 값을 담았습니다. 이 이름은 Rails의 테스트 도우미가 쓰는 이름이라 다른 블록으로 전달되지 않습니다. 다른 이름을 써 주세요."
        end

        names = instance.instance_variables - Proof::FRAMEWORK_VARIABLES.keys
        names.to_h { |name| [name, Values.encode(instance.instance_variable_get(name), "setup의 #{name}")] }
      end

      def call(instance, block, args)
        if block.parameters.any? { |kind, _| %i[keyreq key keyrest].include?(kind) }
          instance.instance_exec(**args, &block)
        else
          instance.instance_exec(*args.values.first(block.parameters.size), &block)
        end
      end

      # A worker takes one waiting job of this shape off the queue and runs it, the
      # way every queue backend does: ActiveJob::Base.execute. If the job is due
      # later, time passes until then first.
      def work(step, fresh_job_id)
        index = @waiting.index { |job| job.shape == step.job }
        return Outcome.new(:missing, nil, "이 작업은 큐에 없습니다", nil, 0) unless index

        job = @waiting.delete_at(index)
        data = Marshal.load(Marshal.dump(job.data))
        data["job_id"] = SecureRandom.uuid if fresh_job_id
        due = data["scheduled_at"] && Time.iso8601(data["scheduled_at"])
        @clock.set(due) if due && due > Time.now
        finish(step.to_s, -> { 0 }, nil) { ActiveJob::Base.execute(data) }
      end

      def finish(doing, assertions, block)
        unit(doing) { yield }
        if (failure = @noted.first)
          return Outcome.new(:failed, failure.class.name, failure.message, location(failure, block), assertions.call)
        end

        Outcome.new(:ok, nil, nil, nil, assertions.call)
      rescue Proven::Error
        raise
      rescue Minitest::Skip => skip
        Outcome.new(:raised, "skip",
          "행동 안에서는 skip을 쓸 수 없습니다(#{skip.message}). 이 상태에서 할 일이 없으면 next로 블록을 끝내세요",
          location(skip, block), assertions.call)
      rescue *@failures => failure
        Outcome.new(:failed, failure.class.name, failure.message, location(failure, block), assertions.call)
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if passes_through?(error)

        Outcome.new(:raised, error.class.name, error.message, location(error, block), assertions.call)
      ensure
        @waiting.concat(@arrived) if @arrived
      end

      def passes_through?(error)
        Runtime.passes_through?(error)
      end

      # Runs a block that may only look, and puts back whatever it moved all the
      # same. Returns the block's value and, if it did more than look, what it did.
      #
      # Rails refuses writes here (while_preventing_writes). The refusal is an
      # exception, and the block - or the app code it calls - may rescue it, so the
      # raise itself is watched for. A write that gets past Rails' refusal shows up
      # as a database that is no longer the same.
      def look(doing)
        time = @clock.reading
        rows = @database.snapshot
        @refused = nil
        @disturbed = nil
        value = nil
        begin
          @looking = true
          value = unit(doing, read_only: true) { yield }
        ensure
          @looking = false
          blocked = @refused
          moved = @clock.reading != time
          @clock.set(Clock.time_at(time)) if moved
          changed = @database.snapshot != rows
          @database.restore(rows) if changed
          @disturbed =
            if blocked
              "데이터베이스에 쓰려고 했습니다(#{blocked.message.to_s.lines.first.to_s.strip[0, 160]})"
            elsif changed then "데이터베이스를 바꿨습니다"
            elsif @arrived&.any? then "작업을 큐에 넣었습니다"
            elsif moved then "시계를 움직였습니다"
            end
        end
        [value, @disturbed]
      end

      def not_an_answer(value)
        got = value.nil? ? "nil" : value.class.name
        "블록이 true나 false가 아닌 것(#{got})을 돌려주었습니다. 참인지 거짓인지로 끝나게 적어 주세요" \
          "(예: .none?, .exists?, == 0). 단언만으로 확인한다면 블록 끝에 true를 적으세요."
      end

      # Wraps a block exactly as Rails wraps a test (see the railtie of Active Support):
      # in the executor when the app says so, and otherwise between two resets.
      # Not executor.wrap: that one is for entry points such as a request or a job. A
      # request made inside it ends it early, and an exception passing through it is
      # handed to the app's error reporter.
      #
      # Only while the block itself runs can the watchdog (see Explorer) interrupt.
      def unit(doing, read_only: false, &block)
        @arrived = nil
        @noted = []
        @busy_with = doing
        guarded = -> { Thread.handle_interrupt(Stuck => :immediate, &block) }
        body = read_only ? -> { ActiveRecord::Base.while_preventing_writes(true, &guarded) } : guarded
        finished = false
        @busy_since = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        begin
          value =
            if Rails.application.config.active_support.executor_around_test_case
              Rails.application.executor.perform(&body)
            else
              forget
              begin
                body.call
              ensure
                forget
              end
            end
          finished = true
          value
        ensure
          @busy_since = nil
          @arrived = take_jobs
          complaint = settle
          # If the block is already ending with an exception, that is what gets reported.
          raise Unsupported, complaint if complaint && finished
        end
      end

      def forget
        ActiveSupport::CurrentAttributes.clear_all
        ActiveSupport::ExecutionContext.clear
      end

      # What a Rails test's teardown does for the test-only stand-ins, and a look at
      # whether the block left the world in a shape that can be judged at all.
      # Returns what is wrong, if anything.
      def settle
        if defined?(ActionMailer::Base) && ActionMailer::Base.delivery_method == :test
          ActionMailer::Base.deliveries.clear
        end

        connections = ActiveRecord::Base.connection_handler.connection_pool_list(:writing).flat_map(&:connections)
        open = connections.select { |connection| connection.transaction_open? || raw_transaction?(connection) }
        if open.any?
          # Rolled back, as a test's teardown would, so that nothing stays locked.
          open.each do |connection|
            connection.rollback_transaction while connection.transaction_open?
            connection.rollback_db_transaction if raw_transaction?(connection)
          end
          return "블록이 데이터베이스 트랜잭션을 연 채로 끝났습니다(열려 있던 트랜잭션은 되돌렸습니다). 이 상태로는 판정을 내릴 수 없습니다."
        end

        if (stranger = @database.stranger)
          return "블록이 설정(database.yml)에 없는 데이터베이스(#{stranger})에 연결했습니다. 그 데이터베이스의 내용은 Proven이 상태로 보지 못합니다."
        end

        return if @clock.stopped?

        "블록이 멈춰 둔 시계를 다시 흐르게 했습니다. 시계가 흐르면 같은 걸음이 매번 다른 결과를 냅니다."
      end

      # A transaction begun behind Active Record's back (begin_db_transaction, raw
      # SQL). Only looked at, through the driver's own handle: asking the adapter
      # for it would change how the adapter behaves afterwards.
      def raw_transaction?(connection)
        raw = connection.instance_variable_get(:@raw_connection)
        raw.respond_to?(:transaction_active?) && raw.transaction_active?
      end

      # An INSERT that leaves out a column the database then fills with its own clock.
      def fills_in_time?(sql, clock_defaults)
        return false if clock_defaults.empty?

        match = sql.match(/\A\s*(?:INSERT|REPLACE)\b.*?\bINTO\s+["`\[]?(\w+)/im) or return false
        columns = clock_defaults[match[1]] or return false
        columns.any? { |column| !sql.include?(column) }
      end

      # ---- the queue -----------------------------------------------------------

      def test_queue?(adapter)
        defined?(ActiveJob::QueueAdapters::TestAdapter) && adapter.is_a?(ActiveJob::QueueAdapters::TestAdapter)
      end

      # Only looks at Active Job if the app has already loaded it; a job class that
      # is loaded later announces its queue with its first job.
      def remember_default_queue
        return unless defined?(ActiveJob) && ActiveJob.autoload?(:Base).nil? && ActiveJob.const_defined?(:Base)

        adapter = ActiveJob::Base.queue_adapter
        return unless test_queue?(adapter)

        @queues << adapter
        take_jobs # whatever was left there before the run is not part of any world
        @unexplorable_jobs.clear
      end

      # Moves what the app has enqueued since the last block out of the test adapter.
      def take_jobs
        @queues.flat_map do |queue|
          # The adapter was told (by the app's own configuration) to run jobs on the spot.
          @unexplorable_jobs["#{queue.class.name}(perform_enqueued_jobs 설정으로 즉시 실행)"] += 1 if queue.performed_jobs.any?
          queue.performed_jobs.clear
          entries = queue.enqueued_jobs.dup
          queue.enqueued_jobs.clear
          entries.map do |entry|
            data = entry.select { |key, _| key.is_a?(String) }
            Waiting.new(data.except(*RANDOM_JOB_KEYS).freeze, data)
          end
        end
      end

      # ---- where things happened ------------------------------------------------

      # The frame of the user's own code closest to where the error happened.
      def location(error, block)
        frames = error.backtrace_locations || []
        file, line = block&.source_location
        frame = frames.find { |candidate| candidate.path == file } if file
        frame ||= frames.find { |candidate| candidate.path.to_s.start_with?("#{Rails.root}/") } unless file
        return "#{relative(frame.path)}:#{frame.lineno}" if frame

        file ? "#{relative(file)}:#{line}" : nil
      end

      def block_location(block)
        file, line = block.source_location
        "#{relative(file)}:#{line}"
      end

      def relative(path)
        root = "#{Rails.root}/"
        path.to_s.start_with?(root) ? path.to_s.delete_prefix(root) : path.to_s
      end
  end
end
