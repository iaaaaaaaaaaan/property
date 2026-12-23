# frozen_string_literal: true

require "securerandom"

module Proven
  # Runs the blocks of one proof against the real app: setup, actions, and checks.
  # Every block runs the way Rails runs the body of a test - wrapped the same way,
  # on a fresh instance of the proof class - but with its own real commits.
  #
  # It also keeps the part of the world that does not live in the database or on
  # the clock, the "scene": what a Rails test would carry from one line to the
  # next on its own instance and in its process. That is the jobs the app has put
  # on its queue, the proof's instance variables, its browser (the cookies and
  # settings of its integration session), and the locale and time zone in force.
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

      # Tells two steps apart exactly (an argument 0.0 is not an argument -0.0).
      def key
        Values.exact([action, args.to_a])
      end
    end

    # A step nobody declared but the app set in motion: a worker picks up one of
    # the waiting jobs and runs it. +job+ is the job without its random id.
    JobStep = Struct.new(:job) do
      def to_s
        "(작업) #{Runtime.show_job(job)}"
      end

      def label
        :"(작업) #{job["job_class"]}"
      end

      def recipe
        { "job" => job["job_class"], "arguments" => job["arguments"], "scheduled_at" => job["scheduled_at"] }
      end

      def key
        Values.exact(job)
      end
    end

    # A job waiting on the queue. +shape+ is everything about it except the ids that
    # are drawn at random; two jobs of the same shape are interchangeable. +entry+
    # is the job as Rails' test adapter keeps it.
    Waiting = Struct.new(:shape, :entry) do
      def key
        Values.exact(shape)
      end
    end

    # See the class comment. A scene is never changed once made.
    Scene = Struct.new(:jobs, :variables, :browser, :ambient)

    # What lasts from one request to the next in an integration session. +key+
    # tells two browsers apart by what the app would see in them; +shown+ is the
    # same for a person to read. +tokens+ are the values Rails drew at random and
    # keeps in the session (see DRAWN): the key leaves them out, but a browser
    # only stays the one it was while they stay the ones they were.
    Browser = Struct.new(:settings, :cookies, :key, :shown, :tokens)

    # How one step ended:
    #   :ok       the block ran to its end
    #   :failed   an assertion inside the action did not hold
    #   :raised   any other exception got out
    #   :missing  the step could not be taken at all (the job is not on the queue,
    #             or a record it was to be given does not exist)
    # After :failed and :raised the block was cut short, so the state it left
    # behind is not a state the app was shown to reach on its own.
    #
    # +seen+ is what the block was answered by the app on the way: for every
    # request it made, the status and where it was sent on to. Two runs of a step
    # that got different answers were not the same run, even if both ran to their
    # end and left the same state behind.
    Outcome = Struct.new(:kind, :error, :message, :location, :assertions, :seen) do
      def signature
        [kind, error, message, assertions, seen]
      end

      def completed?
        kind == :ok
      end
    end

    # A check block's answer. status is :true, :false, or :error (no answer).
    Check = Struct.new(:status, :message, :location)

    # Raised when a block that may only look reaches for the list of sent mail.
    # Not a StandardError, so that no rescue in the app takes it for its own.
    class Peeked < Exception; end # rubocop:disable Lint/InheritException

    # Stands where the list of sent mail is while a block that may only look runs.
    # Sent mail is not part of any state, so there is nothing true to show.
    class Outbox < BasicObject
      def initialize(runtime)
        @runtime = runtime
      end

      def method_missing(name, *)
        @runtime.peeked(
          "보낸 메일을 보거나 메일을 보내려 했습니다(deliveries.#{name}). 보낸 메일은 상태가 아니어서 확인 블록에서는 볼 수 없습니다. " \
          "메일은 보내는 행동 안에서 단언하세요"
        )
      end

      %i[== != ! equal? instance_eval instance_exec].each do |name|
        define_method(name) { |*| method_missing(name) }
      end
    end

    RANDOM_JOB_KEYS = %w[job_id provider_job_id].freeze

    # SQL that asks the database for a random value, and SQL that makes storage
    # belonging to one connection only. Neither can be followed.
    CHANCE = /\b(?:random|randomblob)\s*\(/i
    ELSEWHERE = /\A\s*ATTACH\b|\bCREATE\s+TEMP(?:ORARY)?\b/i
    ORDER_BY = /\bORDER\s+BY\b/i
    NAME = /(?:["`\[]?(\w+)["`\]]?\s*\.\s*)?["`\[]?(\w+)["`\]]?/
    WRITE = /\A\s*(INSERT|REPLACE|UPDATE|DELETE)\b(?:\s+OR\s+\w+)?(?:\s+(?:INTO|FROM))?\s+["`\[]?(\w+)/i
    ROLLBACK = /\A\s*ROLLBACK\b/i
    # An INSERT: 1 the table, 2 the columns it gives values for (if it lists them), 3 DEFAULT VALUES.
    INSERT = /\A\s*(?:INSERT|REPLACE)\b.*?\bINTO\s+["`\[]?(\w+)["`\]]?\s*(?:\(([^)]*)\))?\s*(DEFAULT\s+VALUES\b)?/im
    # A date function of SQLite. Given the word 'now' (or 'subsec' alone) as a bound
    # value, it reads the database's clock just as it does when the word is in the text.
    TIME_FUNCTION = /\b(?:unixepoch|julianday|datetime|date|time|strftime|timediff)\s*\(/i
    CLOCK_WORD = /\A\s*(?:now|subsec|subsecond)\s*\z/i
    CACHE = /\Acache_(?:write|write_multi|delete|delete_multi|delete_matched|increment|decrement|clear|cleanup|prune|read|read_multi|fetch_hit)\.active_support\z/
    NOTHING = [].freeze

    class << self
      attr_accessor :current

      def show_job(job)
        arguments = Array(job["arguments"]).map { |argument| Values.show_job_argument(argument) }.join(", ")
        "#{job["job_class"]}(#{arguments})"
      end

      # exit, a failed require, endless recursion: each ends a block as surely as any
      # exception, and none of them may end Proven. Signals and Proven's own errors may.
      def passes_through?(error)
        error.is_a?(SignalException) || error.is_a?(NoMemoryError) || error.is_a?(Proven::Error)
      end
    end

    # +unseen+: what the app did that Proven cannot follow, with what shows it
    # ({ database_clock: ["SELECT ..."], ... }).
    attr_reader :proof, :clock, :unexplorable_jobs, :unseen, :busy_since, :busy_with, :cache_users

    def initialize(proof, database:, clock:)
      @proof = proof
      @definition = proof.definition
      @database = database
      @clock = clock
      @waiting = []
      @variables = {}.freeze
      @browser = nil
      @ambient = nil
      @queues = []
      @noted = []
      @ordered = {}
      @sorted = {}
      @written = {}
      @meanings = {}
      @expected = []
      @unexplorable_jobs = Hash.new(0)
      @unseen = {}
      @cache_users = []
      @failures = [Minitest::Assertion]
      @failures << RSpec::Expectations::ExpectationNotMetError if defined?(RSpec::Expectations::ExpectationNotMetError)
    end

    # Empties the database and the scene, sets the clock, and runs the setup blocks.
    def start(instant)
      @database.restore(@database.empty)
      @clock.set(instant)
      @waiting = []
      @variables = {}.freeze
      @browser = nil
      self.ambient = @home
      before = @database.snapshot
      instance = @proof.new
      unit("setup") do
        @definition.setups.each { |block| instance.instance_exec(&block) }
        refuse_leftovers(instance)
      end
      raise @noted.first if @noted.any? # an assertion failed in setup and was swallowed

      @waiting = @arrived
      keep(instance, "setup")
      note_ties(before)
    end

    # ---- the scene ---------------------------------------------------------------

    def scene
      Scene.new(@waiting.dup.freeze, @variables, @browser, @ambient)
    end

    def scene=(scene)
      @waiting = scene.jobs.dup
      @variables = scene.variables
      @browser = scene.browser
      @ambient = scene.ambient
    end

    # Tells two scenes apart. The queue counts as which jobs wait, not in which
    # order they came.
    def scene_key
      [waiting_key(@waiting), Values.exact(@variables.to_a), @browser&.key, @ambient]
    end

    # The class names of the jobs waiting right now, the running block's included.
    def pending_jobs
      @queues.flat_map { |queue| queue.enqueued_jobs.map { |entry| entry["job_class"] } }
    end

    # ---- taking steps ------------------------------------------------------------

    # Every step that can be taken from the current state: each action with each
    # choice of arguments, and each waiting job.
    def steps
      before = @database.snapshot
      instance = context
      declared, disturbed = look("행동의 인자 고르기", instance) do
        @definition.actions.flat_map do |action|
          combinations = action.domains.reduce([{}]) do |chosen, (name, domain)|
            chosen.flat_map { |bound| domain.values(instance, bound).map { |value| bound.merge(name => value) } }
          end
          combinations.map { |args| Step.new(action.name, args) }
        end
      end
      raise DefinitionError, "행동의 인자를 고르는 블록은 읽기만 해야 하는데 #{disturbed}." if disturbed

      note_ties(before)
      declared + @waiting.uniq(&:key).map { |job| JobStep.new(job.shape) }
    end

    # Takes one step. With +fresh_job_id+, a job is run under a newly drawn id, so
    # that a job whose effect depends on its id shows up as unrepeatable.
    def perform(step, fresh_job_id: false)
      before = @database.snapshot
      @performing = step
      outcome = step.is_a?(JobStep) ? work(step, fresh_job_id) : act(step)
      note_ties(before)
      outcome
    ensure
      @performing = nil
    end

    # Evaluates a check block (always / sometimes / bound). The block may only look:
    # if it writes, enqueues, moves the clock or changes the scene, there is no
    # answer. Its answer is true or false and nothing else - a truthy relation or
    # a count is no answer.
    def check(property)
      before = @database.snapshot
      where = block_location(property.block)
      instance = context
      value, disturbed = look(property.description, instance) { instance.instance_exec(&property.block) }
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
    rescue Minitest::UnexpectedError => wrapped
      raise wrapped.error if passes_through?(wrapped.error)
      return Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where) if @disturbed

      Check.new(:error, "확인 블록이 예외로 끝났습니다: #{wrapped.error.class}: #{wrapped.error.message}", location(wrapped.error, property.block))
    rescue *@failures => failure
      return Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where) if @disturbed

      Check.new(:false, failure.message, location(failure, property.block))
    rescue Exception => error # rubocop:disable Lint/RescueException
      raise if passes_through?(error)
      return Check.new(:error, "확인 블록은 읽기만 해야 하는데 #{@disturbed}.", where) if @disturbed

      Check.new(:error, "확인 블록이 예외로 끝났습니다: #{error.class}: #{error.message}", location(error, property.block))
    ensure
      note_ties(before) if before
    end

    # Runs +path+ from an empty database, one step after another, with nothing
    # restored behind the app's back. This is what "reproduced" means.
    def replay(instant, path)
      start(instant)
      rows = @database.snapshot
      around = scene
      path.map do |step|
        before = @clock.reading
        outcome = perform(step)
        now_rows = @database.snapshot
        now_around = scene
        changes = @database.changes(rows, now_rows) + scene_changes(around, now_around, step)
        rows = now_rows
        around = now_around
        Verdict::Step.new(step, outcome, changes, @clock.reading - before)
      end
    end

    # Listens, for as long as the block runs, to what the app announces by itself
    # (Active Support notifications; nothing in the app is touched).
    #
    # Jobs. In the test environment Rails gives jobs to its test adapter, which
    # keeps them without running them. Those are taken from there after every
    # block and become part of the scene. A job handed to any other adapter is out
    # of reach (it ran at once, or went to a real queue), and is only counted.
    #
    # SQL. Some statements make the result depend on something Proven neither
    # holds still nor sees: the database's own clock, its random numbers, storage
    # that belongs to one connection, the order of rows that tie on a time.
    #
    # Cache. A value written to a real cache store stays there, outside every state.
    #
    # Each of these is remembered, and then no proof is claimed.
    def watch
      @home = ambient_now
      find_outbox
      @time_columns = @database.time_columns
      @time_tables = Hash.new { |hash, column| hash[column] = [] }
      @time_columns.each { |table, columns| columns.each { |column| @time_tables[column.downcase] << table } }

      subscribers = %w[enqueue.active_job enqueue_at.active_job enqueue_all.active_job].map do |event|
        ActiveSupport::Notifications.subscribe(event) do |_name, _start, _finish, _id, payload|
          adapter = payload[:adapter]
          if test_queue?(adapter)
            @queues << adapter unless @queues.any? { |queue| queue.equal?(adapter) }
            (payload[:jobs] || [payload[:job]]).each do |job|
              @expected << job.job_id if job.respond_to?(:successfully_enqueued?) && job.successfully_enqueued?
            end
          else
            @unexplorable_jobs[adapter.class.name] += 1
          end
        end
      end
      clock_defaults = @database.clock_defaults
      # An app runs the same few statements over and over; each text is judged once.
      judged = {}
      home = Thread.current
      subscribers << ActiveSupport::Notifications.subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
        next if payload[:name] == "SCHEMA"

        sql = payload[:sql].to_s
        @elsewhere ||= "SQL: #{sql}" unless Thread.current == home
        judged.clear if judged.size > 10_000
        kind, ordered, written, removed, timed = judged.fetch(sql) do
          write = sql.match(WRITE)
          verb = write && write[1].upcase
          judged[sql] = [
            if sql.match?(Store::Sqlite::CLOCK) || fills_in_time?(sql, clock_defaults) then :database_clock
            elsif sql.match?(CHANCE) then :database_chance
            elsif sql.match?(ELSEWHERE) then :connection_storage
            end,
            ordered_columns(sql),
            (write[2].downcase if write && verb != "DELETE"),
            if sql.match?(ROLLBACK) then :all
            elsif write && verb != "INSERT" then write[2].downcase
            end,
            sql.match?(TIME_FUNCTION)
          ]
        end
        kind = :database_clock if kind.nil? && timed && clock_word_bound?(payload)
        @unseen[kind] ||= [sql] if kind
        note_order(sql, ordered, written, removed) unless ordered.empty? && @sorted.empty? && written.nil?
      end
      subscribers << ActiveSupport::Notifications.subscribe(CACHE) do |name, _start, _finish, _id, payload|
        store = payload[:store].to_s
        next if store.empty? || store.end_with?("NullStore")
        # Reading counts only if something was there: a value left by an earlier run
        # (a file, a server) is as much outside the state as one written now.
        next if name.start_with?("cache_read.") && !payload[:hit]
        next if name.start_with?("cache_read_multi.") && Array(payload[:hits]).empty?

        # A memory store dies with its process. Any other store keeps what one
        # process wrote for the next one to read.
        kind = store.end_with?("::MemoryStore") ? :cache : :lasting_cache
        @unseen[kind] ||= [store, payload[:key].to_s]
        @cache_users << @performing.key if @performing && @cache_users.size < 64 && !@cache_users.include?(@performing.key)
      end
      remember_default_queue
      # See look: a write that Rails refuses inside a check block is noticed at the
      # moment the refusal is raised. (Switched on once; switching a trace on and
      # off around every check costs more than the checks do.)
      @refusals = TracePoint.new(:raise) do |point|
        @refused ||= point.raised_exception if @looking && point.raised_exception.is_a?(ActiveRecord::ReadOnlyError)
      end
      @refusals.enable
      # Every thread that begins while a block runs (see other_thread).
      @births = TracePoint.new(:thread_begin) { @begun&.push(Thread.current) }
      @births.enable
      yield
    ensure
      @births&.disable
      @refusals&.disable
      subscribers&.each { |subscriber| ActiveSupport::Notifications.unsubscribe(subscriber) }
    end

    # True once the run has done something that rules out a proof.
    def troubled?
      @unseen.any? || @unexplorable_jobs.any?
    end

    # Called by the proof's request helpers (get, post, ...) after each request.
    def observe(response)
      return unless @observed && response

      location = response.headers["Location"].to_s
      @observed << [response.status, location.empty? ? nil : location.sub(/\?.*\z/m, "")]
    rescue StandardError
      nil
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

    # Called when a block that may only look reaches for a record of what happened
    # earlier (sent mail, performed jobs). Such records are not part of any state.
    def peeked(what)
      @peeked ||= what
      raise Peeked, what
    end

    # True while a block that may only look is running.
    def looking?
      @looking ? true : false
    end

    private
      # ---- one block on its instance -------------------------------------------

      # A new instance of the proof, holding what a test's instance would hold at
      # this point: the instance variables and the browser of the current scene.
      def context
        self.ambient = @ambient
        instance = @proof.new
        @variables.each { |name, encoded| instance.instance_variable_set(name, Values.decode(encoded)) }
        open_browser(instance) if @browser
        instance
      end

      # Takes over what the block left on its instance and around it.
      def keep(instance, doing)
        @variables = settled(variables_of(instance, doing))
        @browser = browser_of(instance)
        @ambient = ambient_now
      end

      # A variable that names a record whose row is gone holds nothing from then on:
      # that is what the next block would be handed anyway.
      def settled(variables)
        return variables unless variables.any? { |_, encoded| Values.records?(encoded) }

        now = variables.transform_values { |encoded| Values.settle(encoded) }
        Values.exact(now.to_a) == Values.exact(variables.to_a) ? variables : now.freeze
      end

      # What a block left on its instance goes on to every later block, as in a
      # test. A record is handed on as "which record", and read again each time.
      # A name that Rails' test helpers use for themselves would not arrive.
      def variables_of(instance, doing)
        Proof::FRAMEWORK_VARIABLES.each do |name, kind|
          next if kind == :any || !instance.instance_variable_defined?(name)

          value = instance.instance_variable_get(name)
          next if value.nil? || (kind && Object.const_defined?(kind) && value.is_a?(Object.const_get(kind)))

          raise DefinitionError,
            "#{doing}이(가) #{name}에 값을 담았습니다. 이 이름은 Rails의 테스트 도우미가 쓰는 이름이라 다른 블록으로 전달되지 않습니다. 다른 이름을 써 주세요."
        end

        names = (instance.instance_variables - Proof::FRAMEWORK_VARIABLES.keys).sort
        encoded = names.to_h do |name|
          [name, Values.encode(instance.instance_variable_get(name), "#{doing}의 #{name}")]
        rescue DefinitionError => error
          raise DefinitionError, "#{error.message} 인스턴스 변수는 다음 블록으로 이어집니다. 블록 안에서만 쓰는 값이면 지역 변수에 담으세요."
        end
        Values.exact(encoded.to_a) == Values.exact(@variables.to_a) ? @variables : encoded.freeze
      end

      def act(step)
        action = @definition.action(step.action)
        instance = context
        gone = nil
        args = step.args.transform_values { |encoded| Values.decode(encoded) { |record| gone ||= record } }
        if gone
          return Outcome.new(:missing, nil, "#{gone["record"]}##{gone["id"]}이(가) 이 상태에는 없습니다", nil, 0)
        end

        outcome = finish(step.to_s, instance.method(:assertions), action.block) { call(instance, action.block, args) }
        keep(instance, step.to_s) if outcome.completed?
        outcome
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
        self.ambient = @ambient
        wanted = step.key
        index = @waiting.index { |job| job.key == wanted }
        return Outcome.new(:missing, nil, "이 작업은 큐에 없습니다", nil, 0) unless index

        job = @waiting.delete_at(index)
        data = Marshal.load(Marshal.dump(job.entry)).select { |key, _| key.is_a?(String) }
        data["job_id"] = SecureRandom.uuid if fresh_job_id
        due = data["scheduled_at"] && Time.iso8601(data["scheduled_at"])
        @clock.set(due) if due && due > Time.now
        outcome = finish(step.to_s, -> { 0 }, nil) { ActiveJob::Base.execute(data) }
        if outcome.completed?
          @ambient = ambient_now
          @variables = settled(@variables)
        end
        outcome
      end

      def finish(doing, assertions, block)
        unit(doing) { yield }
        if (failure = @noted.first)
          return Outcome.new(:failed, failure.class.name, failure.message, location(failure, block), assertions.call, seen)
        end

        Outcome.new(:ok, nil, nil, nil, assertions.call, seen)
      rescue Proven::Error
        raise
      rescue Minitest::Skip => skip
        Outcome.new(:raised, "skip",
          "행동 안에서는 skip을 쓸 수 없습니다(#{skip.message}). 이 상태에서 할 일이 없으면 next로 블록을 끝내세요",
          location(skip, block), assertions.call, seen)
      rescue Minitest::UnexpectedError => wrapped
        # Rails' block assertions (assert_difference, assert_nothing_raised, ...) hand
        # on what their block raised wrapped like this. It is an exception, not a
        # failed assertion.
        error = wrapped.error
        raise error if passes_through?(error)

        Outcome.new(:raised, error.class.name,
          "#{error.message} (assert_difference 같은 블록 단언 안에서 난 예외입니다. 예상한 예외라면 assert_raises를 예외가 나는 코드 바로 둘레에 쓰세요)",
          location(error, block), assertions.call, seen)
      rescue *@failures => failure
        Outcome.new(:failed, failure.class.name, failure.message, location(failure, block), assertions.call, seen)
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if passes_through?(error)

        Outcome.new(:raised, error.class.name, error.message, location(error, block), assertions.call, seen)
      ensure
        @waiting = @arrived if @arrived
      end

      # The answers the block got to its requests, in order (see Outcome).
      def seen
        (@observed || NOTHING).dup.freeze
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
      def look(doing, instance)
        time = @clock.reading
        rows = @database.snapshot
        waiting = waiting_key(@waiting)
        @refused = nil
        @peeked = nil
        @disturbed = nil
        value = nil
        mailer = outbox
        sent = mailer&.deliveries
        begin
          mailer.deliveries = Outbox.new(self) if mailer
          @looking = true
          value = unit(doing, read_only: true) { yield }
        ensure
          @looking = false
          mailer.deliveries = sent if mailer
          @disturbed = disturbance(instance, time, rows, waiting)
        end
        [value, @disturbed]
      end

      # Puts back what a look-only block moved, and says what that was (nil if nothing).
      #
      # What a request made in such a block does to the browser's cookies, or to the
      # locale and time zone, is simply dropped with the block: the next block starts
      # from the scene again. Those are not for the block's author to avoid.
      def disturbance(instance, time, rows, waiting)
        blocked = @refused
        moved = @clock.reading != time
        @clock.set(Clock.time_at(time)) if moved
        changed = @database.snapshot != rows
        @database.restore(rows) if changed
        queue = waiting_key(@arrived || [])
        self.ambient = @ambient

        if blocked
          "데이터베이스에 쓰려고 했습니다(#{blocked.message.to_s.lines.first.to_s.strip[0, 160]})"
        elsif changed then "데이터베이스를 바꿨습니다"
        elsif (queue - waiting).any? then "작업을 큐에 넣었습니다"
        elsif queue != waiting then "큐에서 기다리던 작업을 실행하거나 지웠습니다"
        elsif moved then "시계를 움직였습니다"
        elsif @peeked then @peeked
        elsif (name = variable_changed(instance))
          "인스턴스 변수 #{name}을(를) 바꿨습니다. 확인 블록에서 바꾼 값은 다음 블록으로 이어지지 않습니다(블록 안에서만 쓰는 값은 지역 변수에 담으세요)"
        end
      end

      # The name of an instance variable that no longer holds what the block was given.
      def variable_changed(instance)
        names = (instance.instance_variables - Proof::FRAMEWORK_VARIABLES.keys) | @variables.keys
        names.find do |name|
          next true unless instance.instance_variable_defined?(name) && @variables.key?(name)

          Values.exact(Values.encode(instance.instance_variable_get(name), name)) != Values.exact(@variables[name])
        rescue DefinitionError
          true
        end
      end

      def not_an_answer(value)
        got = value.nil? ? "nil" : value.class.name
        "블록이 true나 false가 아닌 것(#{got})을 돌려주었습니다. 참인지 거짓인지로 끝나게 적어 주세요" \
          "(예: .none?, .exists?, == 0). 단언만으로 확인한다면 블록 끝에 true를 적으세요."
      end

      # Wraps a block exactly as Rails wraps a test (see the railtie of Active Support):
      # in the executor when the app says so, and otherwise between the resets Rails'
      # own test helpers make.
      # Not executor.wrap: that one is for entry points such as a request or a job. A
      # request made inside it ends it early, and an exception passing through it is
      # handed to the app's error reporter.
      #
      # Only while the block itself runs can the watchdog (see Explorer) interrupt.
      def unit(doing, read_only: false, &block)
        @arrived = nil
        @noted = []
        @ordered = {}
        @sorted = {}
        @written = {}
        @busy_with = doing
        @expected = []
        @observed = []
        @begun = []
        @elsewhere = nil
        load_queues
        guarded = -> { Thread.handle_interrupt(Stuck => :immediate, &block) }
        body = read_only ? -> { ActiveRecord::Base.while_preventing_writes(true, &guarded) } : guarded
        finished = false
        @busy_since = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        begin
          value =
            if Rails.application.config.active_support.executor_around_test_case
              Rails.application.executor.perform(&body)
            else
              between_resets(&body)
            end
          finished = true
          value
        ensure
          @busy_since = nil
          # Before anything else is touched: a thread still at work may be using it,
          # and then nothing after this block can be relied on, however it ended.
          # If every such thread has ended, an assertion that failed (on whichever
          # thread) or an exception the block ends with is still what gets reported:
          # it happened, and it counts only if it happens again from the very start.
          site, running = other_thread
          if site && (running || (finished && @noted.empty?))
            raise Unsupported,
              "앱이 다른 스레드에서 일을 했습니다(#{site.to_s.delete_prefix("#{Rails.root}/").gsub(/\s+/, " ")[0, 160]}). 스레드가 하는 일은 " \
              "그 블록이 끝난 뒤를 포함해 언제든 일어날 수 있는데, Proven은 블록 하나를 한 걸음으로 보기 때문에 그 사이사이를 따라갈 수 없습니다. " \
              "스레드가 블록 안에서 끝났더라도 마찬가지입니다(늘 그 안에 끝난다고 확인할 방법이 없습니다). " \
              "나중에 할 일을 Active Job으로 큐에 넣으면(perform_later) '나중에 실행되는 걸음'으로 확인할 수 있습니다."
          end
          @arrived = take_jobs
          clear_mail unless @looking
          complaint = settle
          # If the block is already ending with an exception, that is what gets reported.
          raise Unsupported, complaint if complaint && finished
        end
      end

      # Where the app did something on a thread other than this one, if it did, and
      # whether such a thread is still alive: a thread it started while the block
      # ran (whether or not that thread has ended), a thread that is running the
      # app's code right now, or SQL that came from another thread. Threads that
      # libraries keep for themselves (a pool's idle workers, a timer) are not the app's.
      def other_thread
        root = "#{Rails.root}/"
        vendor = "#{root}vendor/"
        proof = "#{@proof.source_file}:"
        ours = ->(place) { place && ((place.start_with?(root) && !place.start_with?(vendor)) || place.start_with?(proof)) }
        begun = @begun || NOTHING
        @begun = nil
        elsewhere = @elsewhere
        @elsewhere = nil

        site = nil
        running = false
        (begun + Thread.list).uniq.each do |thread|
          next if thread == Thread.current || thread.name.to_s.start_with?("proven")

          born = thread.inspect[/\A#<Thread:0x\h+(?:@\S*)? (.+:\d+) [\w ]+>\z/, 1]
          born = nil unless ours.call(born)
          frame = thread.alive? ? thread.backtrace&.find(&ours) : nil
          next unless born || frame

          site ||= born || frame[/\A.+?:\d+/]
          running ||= thread.alive?
        end
        [site || elsewhere, running]
      end

      # What Rails does around a test in an app that does not want its tests wrapped
      # in the executor. Rails' own helpers are called, not copied: what they reset,
      # and how, differs from one Rails line to the next.
      def between_resets
        @resets ||= begin
          require "active_support/current_attributes/test_helper"
          require "active_support/execution_context/test_helper"
          hooks = Module.new do
            def before_setup; end

            def after_teardown; end
          end
          Class.new do
            include hooks
            include ActiveSupport::CurrentAttributes::TestHelper
            include ActiveSupport::ExecutionContext::TestHelper
          end.new
        end
        @resets.before_setup
        begin
          yield
        ensure
          @resets.after_teardown
        end
      end

      # A value that setup put into Current is gone when setup ends, as it is when a
      # request ends. A test would still see it; here every block is a unit of its
      # own. Saying nothing would leave actions that run as nobody.
      def refuse_leftovers(instance)
        session = instance.instance_variable_get(:@integration_session)
        return if session && session.request_count.to_i.positive? # a request sets Current as the app means it to

        left = current_attributes_set
        return if left.empty?

        raise DefinitionError,
          "setup이 끝날 때 #{left.join(", ")}에 값이 남아 있습니다. Current에 넣은 값은 블록이 끝나면 지워지므로" \
          "(요청 하나가 끝날 때처럼) 행동과 확인 블록에서는 보이지 않습니다. 그 값이 필요한 블록 안에서 넣어 주세요. " \
          "setup 안에서만 필요했다면 Current.set(...) do ... end로 감싸면 됩니다."
      end

      def current_attributes_set
        instances = ActiveSupport::CurrentAttributes.send(:current_instances) || {}
        instances.values.flat_map do |current|
          defaults = current.class.defaults
          current.attributes.filter_map do |name, value|
            default = defaults[name]
            next if value.nil? || default.is_a?(Proc) || value == default

            "#{current.class.name}.#{name}"
          end
        end
      rescue StandardError
        []
      end

      # What a Rails test's teardown does for the test-only stand-ins, and a look at
      # whether the block left the world in a shape that can be judged at all.
      # Returns what is wrong, if anything.
      def settle
        connections = ActiveRecord::Base.connection_handler.connection_pool_list(:writing).flat_map(&:connections)
        # A connection in the hands of another living thread (a library's worker) is
        # left alone: reaching into it could wait for that thread forever.
        connections = connections.reject do |connection|
          owner = connection.owner
          owner && owner != Thread.current && owner.alive?
        end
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

      # ---- sent mail -------------------------------------------------------------

      # Where mail goes in the test environment. In an app with Action Mailer, the
      # mail library's test mailer is loaded up front (Action Mailer itself is not):
      # were it first loaded in the middle of a look-only block, that block would
      # read a list nobody guards.
      def outbox
        return @outbox if defined?(@outbox) && @outbox
        return nil unless defined?(::Mail) && ::Mail.autoload?(:TestMailer).nil? && ::Mail.const_defined?(:TestMailer, false)

        @outbox = ::Mail::TestMailer
      end

      def find_outbox
        return unless defined?(::ActionMailer)

        require "mail"
        @outbox = ::Mail::TestMailer
      end

      # Every block starts with an empty outbox, as a mailer test does.
      def clear_mail
        outbox&.deliveries&.clear
      end

      # ---- the locale and the time zone ------------------------------------------

      # Both outlive a request that sets them without setting them back (they belong
      # to the thread, not the request), so they are carried like everything else.
      def ambient_now
        [I18n.locale, Time.zone&.name]
      end

      def ambient=(wanted)
        return if wanted.nil? || wanted == ambient_now

        I18n.locale = wanted[0]
        Time.zone = wanted[1] == Time.zone_default&.name ? nil : wanted[1]
      end

      # ---- the browser -----------------------------------------------------------

      # What the block's integration session holds now. A session the block never
      # touched is the one it was given.
      def browser_of(instance)
        session = instance.instance_variable_get(:@integration_session)
        return @browser if session.nil?

        settings = [session.host, session.https? ? true : false, session.remote_addr, session.accept, session.default_url_options].freeze
        cookies = session.cookies.instance_variable_get(:@cookies)
        unless cookies.is_a?(Array) && cookies.all? { |cookie| cookie.respond_to?(:raw) && cookie.respond_to?(:to_h) }
          raise Unsupported, "통합 세션의 쿠키를 읽을 수 없습니다(이 rack-test 버전은 다루지 못합니다). 쿠키가 이어지는 세계는 확인할 수 없습니다."
        end
        return nil if cookies.empty? && settings == pristine_settings

        read = cookies.map { |cookie| meaning(cookie, settings) }
        meanings = cookies.zip(read).map { |cookie, (meant, _)| [cookie.name, cookie.to_h.reject { |name, _| name == "value" }, meant] }
        tokens = read.flat_map(&:last).freeze
        key =
          begin
            Values.exact([settings, meanings])
          rescue TypeError
            raise Unsupported, "통합 세션의 설정(default_url_options 등)에 상태로 담을 수 없는 값이 있습니다."
          end
        # The same browser as before only if the app would also find the same
        # tokens in it. (After reset_session the session reads the same but its id
        # is another one: the next block must be handed the new one, as the real
        # browser would hold it.)
        return @browser if @browser && @browser.key == key && @browser.tokens == tokens

        Browser.new(settings, cookies.dup.freeze, key, shown_browser(settings, meanings), tokens)
      end

      def open_browser(instance)
        session = instance.integration_session
        host, https, remote_addr, accept, url_options = @browser.settings
        session.host!(host)
        session.https!(https)
        session.remote_addr = remote_addr
        session.accept = accept
        session.default_url_options = Marshal.load(Marshal.dump(url_options)) unless session.default_url_options == url_options
        jar = session.cookies
        @browser.cookies.each { |cookie| jar << cookie }
      end

      def pristine_settings
        @pristine_settings ||= begin
          fresh = @proof.new.integration_session
          [fresh.host, false, fresh.remote_addr, fresh.accept, fresh.default_url_options].freeze
        end
      end

      # What the app would read from a cookie. Rails encrypts a cookie afresh every
      # time it writes it, so the bytes differ even when nothing changed. The same
      # goes for the values Rails draws at random and keeps in the session (DRAWN):
      # that one is there is kept, which one it is is not. This rests on the app
      # treating them as Rails does, as tokens that mean nothing in themselves -
      # which the second run checks, by drawing other ones (see Explorer#derive).
      # Two browsers are the same browser when the app reads the same from both.
      DRAWN = %w[session_id _csrf_token].freeze

      # [what the cookie means, the tokens drawn at random that it carries]
      #
      # A cookie past its expiry date is not sent any more, and Rails would not read
      # it if it were. It still is the cookie it was: what it held is read as of the
      # last second it was good for, and it is marked as lapsed. (Taking it by its
      # raw text instead would tell apart two browsers that differ only in how
      # their cookie happened to be encrypted.)
      def meaning(cookie, settings)
        @meanings.clear if @meanings.size > 50_000
        @meanings[[cookie.raw, @clock.reading]] ||=
          if (lapsed = cookie.expires) && lapsed < Time.now
            now = @clock.reading
            begin
              @clock.set(lapsed - 1)
              meant, tokens = read_cookie(cookie, settings)
              [meant + [:lapsed], tokens]
            ensure
              @clock.set(Clock.time_at(now))
            end
          else
            read_cookie(cookie, settings)
          end
      end

      def read_cookie(cookie, settings)
        url = "#{settings[1] ? "https" : "http"}://#{settings[0]}/"
        env = Rails.application.env_config.merge(Rack::MockRequest.env_for(url, "HTTP_COOKIE" => cookie.raw))
        jar = ActionDispatch::Request.new(env).cookie_jar
        kind = :encrypted
        value = jar.encrypted[cookie.name]
        if value.nil?
          kind = :signed
          value = jar.signed[cookie.name]
        end
        return [[:plain, cookie.value], NOTHING] if value.nil?

        tokens = NOTHING
        if value.is_a?(Hash) && cookie.name == session_cookie
          tokens = DRAWN.filter_map { |key| value[key].to_s if value.key?(key) }
          value = value.to_h { |key, entry| [key, DRAWN.include?(key) ? :drawn : entry] }
        end
        Marshal.dump(value)
        [[kind, value], tokens]
      rescue StandardError
        [[:plain, cookie.value], NOTHING]
      end

      # The name of the cookie that holds the whole session, if the app keeps its
      # sessions in a cookie (Rails' default).
      def session_cookie
        return @session_cookie if defined?(@session_cookie)

        config = Rails.application.config
        store = config.session_store
        @session_cookie =
          if store.is_a?(Class) && store <= ActionDispatch::Session::CookieStore
            config.session_options[:key].to_s
          end
      end

      def shown_browser(settings, meanings)
        shown = {}
        %w[host https remote_addr accept default_url_options].each_with_index do |name, position|
          shown[name] = settings[position].inspect unless settings[position] == pristine_settings[position]
        end
        meanings.each do |name, _, (_, value, lapsed)|
          value = value.reject { |key, entry| key == "session_id" && entry == :drawn } if value.is_a?(Hash)
          shown["쿠키 #{name}"] = (value.is_a?(String) ? value[0, 60].inspect : value.inspect.gsub(":drawn", "(무작위 값)")) +
            (lapsed ? " (만료됨)" : "")
        end
        shown
      end

      # ---- what a step changed besides rows, for a person to read ------------------

      def scene_changes(before, after, step)
        changes = []
        gone = before.jobs.map(&:shape)
        gone.delete_at(gone.index(step.job) || gone.size) if step.is_a?(JobStep)
        came = after.jobs.map(&:shape)
        gone.each { |shape| (index = came.index(shape)) ? came.delete_at(index) : changes << note("큐", "- #{Runtime.show_job(shape)}") }
        came.each { |shape| changes << note("큐", "+ #{Runtime.show_job(shape)}") }

        (before.variables.keys | after.variables.keys).each do |name|
          from = before.variables[name]
          to = after.variables[name]
          next if Values.exact(from) == Values.exact(to)

          changes << note("변수", "#{name}: #{before.variables.key?(name) ? Values.show(from) : "(없음)"} → #{after.variables.key?(name) ? Values.show(to) : "(없음)"}")
        end

        from = before.browser&.shown || {}
        to = after.browser&.shown || {}
        (from.keys | to.keys).each do |name|
          changes << note("브라우저", "#{name}: #{from.fetch(name, "(없음)")} → #{to.fetch(name, "(없음)")}") unless from[name] == to[name]
        end
        if before.browser && after.browser && before.browser.tokens.any? && before.browser.tokens != after.browser.tokens
          changes << note("브라우저", "세션의 무작위 값(세션 id·CSRF 토큰)이 새로 뽑혔습니다")
        end

        unless before.ambient == after.ambient
          names = ["I18n.locale", "Time.zone"]
          2.times do |position|
            next if before.ambient[position] == after.ambient[position]

            changes << note("환경", "#{names[position]}: #{before.ambient[position].inspect} → #{after.ambient[position].inspect}")
          end
        end
        changes
      end

      def note(about, text)
        Database::Change.new(about, :note, nil, text)
      end

      # ---- SQL that cannot be followed ---------------------------------------------

      def clock_word_bound?(payload)
        binds = payload[:type_casted_binds]
        binds = binds.call if binds.respond_to?(:call)
        Array(binds).any? { |value| value.is_a?(String) && value.match?(CLOCK_WORD) }
      rescue StandardError
        false
      end

      # An INSERT that leaves out a column the database then fills with its own clock.
      # Only the list of columns the statement gives values for counts: the column's
      # name also appears after RETURNING, where Rails asks for what the database put in.
      def fills_in_time?(sql, clock_defaults)
        return false if clock_defaults.empty?

        match = sql.match(INSERT) or return false
        columns = clock_defaults[match[1]] or return false
        return true if match[3]       # DEFAULT VALUES: every column is left to the database
        return false unless match[2]  # no list: every column is given a value

        given = match[2].scan(/\w+/).map(&:downcase)
        columns.any? { |column| !given.include?(column.downcase) }
      end

      # The time columns a statement sorts by: [[table, column], ...]. When the
      # statement does not say which table a column belongs to, every table that has
      # such a column and is named in the statement counts (all of them, if none is).
      def ordered_columns(sql)
        return NOTHING if @time_tables.empty? || !sql.match?(ORDER_BY)

        pairs = []
        sql.split(ORDER_BY).drop(1).each do |rest|
          rest.split(/\b(?:LIMIT|OFFSET)\b/i, 2).first.to_s.scan(NAME) do |qualifier, name|
            tables = @time_tables.fetch(name.downcase, nil) or next
            owners = tables.select { |table| qualifier && table.casecmp?(qualifier) }
            owners = tables.select { |table| sql.match?(/\b#{Regexp.escape(table)}\b/i) } if owners.empty?
            owners = tables if owners.empty?
            owners.each { |table| pairs << [table, @time_columns[table].find { |column| column.casecmp?(name) }] }
          end
        end
        pairs.uniq.freeze
      end

      # Called for every statement of the running block that sorts by a time, or that
      # writes. The rows are looked at when the block has ended (see note_ties). That
      # misses one thing: rows that tied only in the middle of the block - written by
      # it, sorted, and then changed, removed or rolled back before it ended. Such a
      # block is reported without looking.
      def note_order(sql, ordered, written, removed)
        if removed && !@sorted.empty?
          sorted = @sorted.find { |(table, _), _| removed == :all || table.downcase == removed }
          @unseen[:time_ties] ||= [sorted[1], sorted[0].join("."), nil] if sorted
        end
        ordered.each do |pair|
          @ordered[pair] ||= sql
          @sorted[pair] ||= sql if @written[pair[0].downcase]
        end
        @written[written] = true if written
      end

      # Two rows with the same time in a column the app sorted by: in which order the
      # database hands them out is not for the app to rely on. And where the tie only
      # exists because the clock stands still, the real order would be another.
      def note_ties(before)
        return if @ordered.empty? || @unseen.key?(:time_ties)

        after = @database.snapshot
        @ordered.each do |(table, column), sql|
          value = @database.tie(before, table, column) || @database.tie(after, table, column) or next
          @unseen[:time_ties] = [sql, "#{table}.#{column}", value.to_s]
          break
        end
        @ordered = {}
      end

      # ---- the queue -----------------------------------------------------------

      def waiting_key(jobs)
        jobs.map(&:key).sort
      end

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

      # While a block runs, the waiting jobs are where a test would find them: in
      # the test adapter of their class. (A copy each time: the app may change what
      # it finds there.)
      def load_queues
        @waiting.each do |job|
          adapter = job.entry[:job].queue_adapter
          unless test_queue?(adapter)
            raise Unsupported, "#{job.shape["job_class"]}의 큐 어댑터가 실행 중에 바뀌었습니다(#{adapter.class.name}). 기다리던 작업을 이어서 탐색할 수 없습니다."
          end

          @queues << adapter unless @queues.any? { |queue| queue.equal?(adapter) }
          adapter.enqueued_jobs << Marshal.load(Marshal.dump(job.entry))
          @expected << job.entry["job_id"]
        end
      end

      # Moves everything that waits out of the test adapters again: what waited
      # before the block and is still there, and what the block added.
      #
      # Every job that waited before the block, and every job the block put on the
      # queue, must be there now. One that is not was run on the spot or thrown
      # away - by a test helper (perform_enqueued_jobs, assert_performed_jobs,
      # assert_emails, clear_enqueued_jobs) or by the adapter's own settings. Either
      # way, what that job does when it runs later is no longer explored.
      def take_jobs
        performed = []
        entries = @queues.flat_map do |queue|
          performed.concat(queue.performed_jobs.map { |entry| entry["job_id"] })
          queue.performed_jobs.clear
          waiting = queue.enqueued_jobs.dup
          queue.enqueued_jobs.clear
          waiting
        end
        missing = @expected - entries.map { |entry| entry["job_id"] } - performed
        @expected = []
        unless @looking
          # (A job run on the spot may be back on the queue by now: retry_on.)
          @unexplorable_jobs[:performed] += 1 if performed.any?
          @unexplorable_jobs[:removed] += 1 if missing.any?
        end
        entries.map do |entry|
          data = entry.select { |key, _| key.is_a?(String) }
          Waiting.new(data.except(*RANDOM_JOB_KEYS).freeze, entry)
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
