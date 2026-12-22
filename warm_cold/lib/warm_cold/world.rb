module WarmCold
  # Lets something happen without leaving a trace in the test that is running.
  module World
    CLOCKS = { Time => :now, DateTime => :now, Date => :today }

    # RSpec and Minitest raise expectation failures that are not StandardErrors.
    HARMLESS = Module.new do
      def self.===(error) = !(NoMemoryError === error || SignalException === error || SystemExit === error)
    end

    class Queue < (defined?(ActiveJob::QueueAdapters::AbstractAdapter) ? ActiveJob::QueueAdapters::AbstractAdapter : Object)
      LIMIT = 100

      def initialize = @jobs = []
      def enqueue(job) = @jobs << job.serialize
      def enqueue_after_transaction_commit? = true

      # Jobs meant for later than the next minute would not have run by the time the page is opened again.
      def enqueue_at(job, timestamp) = (enqueue(job) if timestamp <= Time.now.to_f + 60)

      def drain
        LIMIT.times do
          job = @jobs.shift or break
          World.savepoint { run(job) }
        rescue HARMLESS
          # A job that fails would be retried or dropped in production; its writes are rolled back here.
        end
      end

      private
        # A job that sends a request to its own app ends the execution context twice under test, and Rails 8.1 is left without one.
        def run(job)
          ActiveJob::Base.execute(job)
        ensure
          context = ActiveSupport::ExecutionContext
          context.flush if context.respond_to?(:flush) && context.to_h.nil?
        end
    end

    module QueueSwap
      def queue_adapter = World.queue || super
    end

    module_function

    def queue = @queue

    def with_jobs
      @queue = Queue.new
      yield.tap { @queue.drain }
    ensure
      @queue = nil
    end

    def savepoint(&) = ActiveRecord::Base.transaction(requires_new: true, joinable: false, &)

    # Rolls back every database the app writes to.
    def sandbox(pools = ActiveRecord::Base.connection_handler.connection_pool_list(:writing), &block)
      pool, *rest = pools
      return block.call unless pool
      result = nil
      pool.with_connection do |connection|
        connection.transaction(requires_new: true, joinable: false) do
          result = sandbox(rest, &block)
          raise ActiveRecord::Rollback
        end
      end
      result
    end

    # Stops the clock, so that a difference comes from the change and not from the seconds between two renders.
    # Whatever the test did to the clock itself (travel_to, Timecop) is put back.
    def at(time)
      before = CLOCKS.to_h { |type, name| [ type, type.singleton_class.instance_method(name) ] }
      stopped = { Time => time, DateTime => time.to_datetime, Date => time.to_date }
      silence_warnings do
        CLOCKS.each { |type, name| type.define_singleton_method(name) { |*, **options| options[:in] ? stopped[type].getlocal(options[:in]) : stopped[type].dup } }
      end
      yield
    ensure
      silence_warnings { before&.each { |type, original| type.singleton_class.define_method(CLOCKS[type], original) } }
    end

    def quietly
      adapter = ActiveJob::Base.queue_adapter
      jobs = %i[ enqueued_jobs performed_jobs ].select { |name| adapter.respond_to?(name) }.index_with { |name| adapter.public_send(name).dup }
      mails = ActionMailer::Base.deliveries.dup if defined?(ActionMailer::Base)
      yield
    ensure
      jobs&.each { |name, was| adapter.public_send(name).replace(was) }
      ActionMailer::Base.deliveries.replace(mails) if mails
    end
  end
end
