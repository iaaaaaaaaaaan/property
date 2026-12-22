# frozen_string_literal: true

module Proven
  # Runs the blocks of one proof against the real app: setup, actions, and checks.
  # Every block runs the way Rails runs the body of a test - wrapped the same way,
  # on a fresh instance of the proof class - but with its own real commits.
  class Runtime
    Step = Struct.new(:action, :args) do
      def to_s
        "#{action}(#{args.map { |name, value| "#{name}: #{Values.show(value)}" }.join(", ")})"
      end
    end

    # How one run of an action ended: :ok, :failed (an assertion inside the action
    # did not hold) or :raised (any other exception got out of the block).
    Outcome = Struct.new(:kind, :error, :message, :location, :assertions) do
      def signature
        [kind, error, message]
      end
    end

    # A check block's answer. status is :true, :false, or :error (the block itself broke).
    Check = Struct.new(:status, :message, :location)

    class << self
      attr_accessor :current
    end

    attr_reader :proof, :clock, :job_count

    def initialize(proof, database:, clock:)
      @proof = proof
      @definition = proof.definition
      @database = database
      @clock = clock
      @variables = {}
      @job_count = 0
      @failures = [Minitest::Assertion]
      @failures << RSpec::Expectations::ExpectationNotMetError if defined?(RSpec::Expectations::ExpectationNotMetError)
    end

    # Empties the database, sets the clock, and runs the setup blocks.
    def start(instant)
      @database.restore(@database.empty)
      @clock.set(instant)
      instance = @proof.new
      unit { @definition.setups.each { |block| instance.instance_exec(&block) } }
      names = instance.instance_variables - Proof::FRAMEWORK_VARIABLES
      @variables = names.to_h { |name| [name, Values.encode(instance.instance_variable_get(name), "setup의 #{name}")] }
    end

    def variables
      @variables
    end

    # Every step that can be taken from the current state.
    def steps
      instance = context
      unit(read_only: true) do
        @definition.actions.flat_map do |action|
          combinations = action.domains.reduce([{}]) do |chosen, (name, domain)|
            chosen.flat_map { |bound| domain.values(instance, bound).map { |value| bound.merge(name => value) } }
          end
          combinations.map { |args| Step.new(action.name, args) }
        end
      end
    end

    def perform(step)
      action = @definition.action(step.action)
      instance = context
      unit do
        args = step.args.transform_values { |encoded| Values.decode(encoded) }
        call(instance, action.block, args)
      end
      Outcome.new(:ok, nil, nil, nil, instance.assertions)
    rescue Proven::Error
      raise
    rescue *@failures => failure
      Outcome.new(:failed, failure.class.name, failure.message, location(failure, action.block), instance.assertions)
    rescue StandardError => error
      Outcome.new(:raised, error.class.name, error.message, location(error, action.block), instance.assertions)
    end

    # Evaluates a check block (always / sometimes / bound) without letting it write.
    def check(property)
      instance = context
      value = unit(read_only: true) { instance.instance_exec(&property.block) }
      value ? Check.new(:true) : Check.new(:false, "블록이 #{value.inspect}을(를) 돌려주었습니다")
    rescue Proven::Error
      raise
    rescue *@failures => failure
      Check.new(:false, failure.message, location(failure, property.block))
    rescue ActiveRecord::ReadOnlyError => error
      Check.new(:error, "확인 블록은 읽기만 해야 하는데 데이터베이스에 쓰려고 했습니다: #{error.message}", location(error, property.block))
    rescue StandardError => error
      Check.new(:error, "확인 블록이 예외로 끝났습니다: #{error.class}: #{error.message}", location(error, property.block))
    end

    # Runs +path+ from an empty database, one step after another, with nothing
    # restored behind the app's back. This is what "reproduced" means.
    def replay(instant, path)
      start(instant)
      previous = @database.snapshot
      path.map do |step|
        outcome = perform(step)
        current = @database.snapshot
        shown = Verdict::Step.new(step, outcome, @database.changes(previous, current))
        previous = current
        shown
      end
    end

    # Jobs put on a queue are behaviour that happens later. They are counted here so
    # that a verdict never silently pretends they do not exist.
    def watch_jobs
      events = %w[enqueue.active_job enqueue_at.active_job enqueue_all.active_job]
      subscribers = events.map do |event|
        ActiveSupport::Notifications.subscribe(event) { @job_count += 1 }
      end
      yield
    ensure
      subscribers&.each { |subscriber| ActiveSupport::Notifications.unsubscribe(subscriber) }
    end

    private
      def context
        instance = @proof.new
        @variables.each { |name, encoded| instance.instance_variable_set(name, Values.decode(encoded)) }
        instance
      end

      def call(instance, block, args)
        if block.parameters.any? { |kind, _| %i[keyreq key keyrest].include?(kind) }
          instance.instance_exec(**args, &block)
        else
          instance.instance_exec(*args.values.first(block.parameters.size), &block)
        end
      end

      # Wraps a block exactly as Rails wraps a test (see the railtie of Active Support):
      # in the executor when the app says so, and otherwise between two resets.
      # Not executor.wrap: that one is for entry points such as a request or a job. A
      # request made inside it ends it early, and an exception passing through it is
      # handed to the app's error reporter.
      def unit(read_only: false, &block)
        body = read_only ? -> { ActiveRecord::Base.while_preventing_writes(true, &block) } : block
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
      ensure
        tidy
      end

      def forget
        ActiveSupport::CurrentAttributes.clear_all
        ActiveSupport::ExecutionContext.clear
      end

      # What a Rails test's teardown does for the test-only stand-ins.
      def tidy
        if defined?(ActionMailer::Base) && ActionMailer::Base.delivery_method == :test
          ActionMailer::Base.deliveries.clear
        end

        ActiveRecord::Base.connection_handler.connection_pool_list(:writing).each do |pool|
          next unless pool.connections.any?(&:transaction_open?)

          raise Unsupported, "블록이 데이터베이스 트랜잭션을 연 채로 끝났습니다. 이 상태로는 판정을 내릴 수 없습니다."
        end
      end

      # The frame of the user's own code closest to where the error happened.
      def location(error, block)
        file, line = block.source_location
        frame = error.backtrace_locations&.find { |candidate| candidate.path == file }
        frame ? "#{relative(frame.path)}:#{frame.lineno}" : "#{relative(file)}:#{line}"
      end

      def relative(path)
        root = "#{Rails.root}/"
        path.to_s.start_with?(root) ? path.to_s.delete_prefix(root) : path.to_s
      end
  end
end
