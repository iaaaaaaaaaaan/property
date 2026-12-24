# frozen_string_literal: true

module Proven
  # Runs the real app through every case of a proof's world.
  #
  # Starting from the state the setup blocks build, it takes every possible step
  # from every state it reaches (breadth first, so the first counterexample found
  # is a shortest one), until no step leads anywhere new. Only then - and only
  # after everything has been run a second time with the same results - can a
  # property be called proved.
  #
  # None of this runs in the process that holds the Explorer. The search, the
  # second run and every reproduction each happen in a child process forked from
  # it (see Child), so each starts from an app that has run nothing yet. What they
  # find comes back as plain data, and the verdicts are worked out here.
  class Explorer
    # +answers+ holds what every property said in this state: [property number, status].
    # +parent+ is the number of the state this one was first reached from.
    Node = Struct.new(:id, :snapshot, :clock, :scene, :key, :parent, :step, :depth, :answers)
    # A state a bound left out. Kept only so that the bound can be asked again.
    Outside = Struct.new(:snapshot, :clock, :scene, :bound)
    Transition = Struct.new(:from, :step, :outcome, :key)
    Problem = Struct.new(:kind, :message, :path)
    # +pause+: nil, or the microseconds that passed before each step of the run
    # that showed it (see pursue).
    # +manner+: nil, or the other way in which the run was lived through (see MANNERS).
    # (+drew+: for one from a real execution - the first number the app drew at
    # random in that execution, [what, where]; nil if it drew none.)
    # (+worlds+: for one from a real execution - the worlds its steps were listed
    # in, by their position: see worlds_of.)
    Finding = Struct.new(:path, :message, :location, :pause, :manner, :drew, :worlds)

    DEFAULT_BUDGET = { states: 20_000, seconds: 300.0 }.freeze
    MINIMUM_RECHECKS = 64
    # How many states are each gone through once more by a process that has done
    # nothing else: every state of a world this small, and of a larger one this
    # many and one in FRESH_SHARE of the rest.
    # From how many states on a search that ran into a limit says what varied most.
    VARIED_FROM = 30
    FRESH_STARTS = 24
    FRESH_SHARE = 50
    # The pace of the clock in the second run: [microseconds it moves on at each
    # reading, microseconds it is ahead of where the search had it]. The search read
    # a microsecond at a time. Here every reading lies further from the one before
    # and ends in other digits - an odd one where the search read an even one - so
    # an app that makes something of the distance between two readings, or of the
    # digits below the second, ends some step differently (see audit).
    AUDIT_PACE = [3, 1].freeze
    # ... and in every other one of the processes of audit_fresh_starts.
    FRESH_PACE = [2, 0].freeze
    # The usual pace, the one of the search.
    USUAL_PACE = [1, 0].freeze
    # The slow pace - of the other fresh starts, of the walks of audit_paces, and
    # of the second run of a finding from scratch: the clock is moved on about a
    # millisecond before every step, and about as much at every reading, or as
    # much of it as fits (see slow_pace). Two times that shared a millisecond at
    # the usual pace no longer do.
    SLOW = 1009
    # Microseconds the clock may get ahead in one run at that pace: most of a
    # second, as long as nobody wrote down a fraction of a second. A fraction a
    # proof or the app wrote down itself - a job due at "10:00:00.25" - should stay
    # ahead of the clock at either pace, or the clock would pass it at one pace
    # and not at the other. So the clock stops short of the smallest one the
    # search met (see room), and where that one lies below REACH, it keeps to
    # REACH as if there were none.
    ROOM = 800_000
    REACH = 100_000
    # How many of the first steps of each kind the search takes twice on the spot
    # (see rehearse).
    REHEARSALS = 2
    # Problems that mean the world did not run as the real app would: time did not
    # pass as real time does, or a store outside the process handed one run what
    # another had left there. What such a world shows is taken neither as a proof
    # nor as a counterexample.
    # (+rhythm+: something the search found shows at one pace of the clock and not
    # at another. +boot+: the app read the database while it booted.)
    # (+real_clock+: the app asked the operating system for the time of day, or
    # how much time has gone by in a world where time is made to pass, or it ran
    # another program, which sees no clock but the operating system's.
    # +file_clock+: it read the time of a file. +nap+: it rested for a part of a
    # second. +load_clock+: a class read the clock while it was being loaded, at
    # another time than the world's beginning.)
    # (+index_layout+: the app went to the tables a full-text index keeps beside
    # itself, which are not put back from step to step.)
    # (+clock_word+: the word 'now' was handed to SQL as a value, where a date
    # function of the database may come to be given it.)
    DISTORTED = %i[time_ties database_clock lasting_cache rhythm boot real_clock file_clock nap load_clock deadline index_layout clock_word].freeze
    # How far into its second (in microseconds) the clock is started for the walks
    # that are to show what the app makes of where in a second it is (see
    # audit_late_starts): past the half, where rounding goes up.
    LATE = 600_000
    # The other ways in which real executions are lived through, by the kind of
    # problem that calls for them (see audit_seconds, audit_late_starts):
    # [:apart, whole seconds that pass before each step] and
    # [:late, how far into its second the clock starts].
    # (+stamps+: see audit_stamps. What its other pass finds, where the steps
    # follow each other within one second, is of the kind +stamps_near+: the
    # executions are then lived through as for a problem of the kind +pace+ -
    # see pace_suspected?.)
    MANNERS = { passing: [:apart, 1].freeze, phase: [:late, LATE].freeze, stamps: [:apart, 1].freeze }.freeze
    # (A problem of the kind +pace+ - a state that does something else when its
    # times lie further apart - is neither of these nor hidden state: nothing is
    # proved in such a world, but a counterexample that shows at either pace
    # stands. And what the app does when time passes between its steps, as it
    # does in real life, can be lived through: see pursue.)
    # Signs that the app keeps state where the search cannot see it (see pursue).
    # (+chance+: a number was drawn at random; which one, no state holds.
    # +database_chance+: the database was asked for one.)
    HIDDEN = %i[unrepeatable cache chance database_chance].freeze
    # Problems after which not even a single run from scratch can be relied on:
    # the world could not be started, or its own bounds do not stay put.
    UNSTARTABLE = %i[setup definition unsupported bound arguments unsteady_bound].freeze
    # How far the search for a real execution goes: no execution longer than
    # +steps+ (or than the longest path the search itself took, if that is longer),
    # and no more than +paths+ of them or +seconds+ in all.
    PURSUIT = { paths: 300, seconds: 60.0, steps: 8 }.freeze
    # How often in all a run is made from scratch before what it showed counts as
    # found (see keeps_showing).
    CONFIRMING_RUNS = 20
    # The longest pause before a step that a run found with pauses is made with
    # once more (see keeps_paused): a quarter of a second, or what fits.
    LONG_PAUSE = 250_000
    NO_RUNS = Result::ActionStats.new(0, 0, 0, 0, 0, 0).freeze

    # +boot+: what happened before any world began that no proof can be judged
    # after, in words: the app read the database or drew a number at random while
    # it booted or while the proof file was read (see Runner).
    # +load_clock+: where classes of the app (or its initializers) read the clock
    # while they were loaded, before any world began.
    def initialize(proof, database:, instant:, budget: {}, progress: nil, keep_going: false, boot: [], load_clock: [])
      @keep_going = keep_going
      @boot = Array(boot)
      @load_clock = load_clock
      @proof = proof
      @definition = proof.definition
      # Properties are spoken of by number wherever results cross from one process
      # to another: a block cannot make that trip.
      @properties = @definition.properties
      @database = database
      @instant = @definition.clock || instant
      @budget = DEFAULT_BUDGET.merge(@definition.budget).merge(budget.compact)
      @progress = progress
      @clock = Clock.new
      @clock.origin = @clock.dawn = @instant.to_i
      @runtime = Runtime.new(proof, database: database, clock: @clock)
      @runtime.patience = @budget[:seconds]

      @nodes = []
      @outside = []
      @transitions = []
      @steps = {}
      @problems = []
      @candidates = {}
      @witnesses = {}
      @check_errors = {}
      @cut = Hash.new(0)
      @job_classes = []
      @action_stats = {}
      @closed = false
      @stopped = nil
      @complete_depth = 0
      @rechecked = 0
      @rechecked_checks = 0
      @fresh_starts = 0
      @fresh_runs = 0
      @redrawn = 0
      @variants = nil
      # (for a proof that says opaque_tokens) What going through the world with
      # random bytes drawn anew came to: { passes:, states:, runs:, values:,
      # redrawn:, unturned:, owed: } (see audit_tokens, in_reverse).
      @anew = nil
      @audited = false
      @initial_rows = nil
      @troubled = false
      @traces = {}
      @pursuit = nil
      @hunted = {}
      @cache_users = []
      @clock_peak = 0
      @walked = 0
      @walked_runs = 0
      # How many states were walked to with a second before each step, and with
      # the clock started late in its second; and how many steps that took.
      @apart = 0
      @apart_runs = 0
      @late = 0
      # (for a world that makes ids which carry the time they were made at) What
      # going through it with those ids told the clock's time came to, and - in
      # the process that does it - how: [:apart or :slow, [stride, gap]] (see
      # audit_stamps).
      @stamped = nil
      @stamping = nil
      @stood_in = 0
      @beyond = {}
      @pace = nil
      @least_written = nil
      @loaded = []
      @setup_loads = 0
      # How many of those constants the search had loaded when it took each step
      # (in step with @transitions).
      @load_marks = []
      @unloaded = 0
      @unloaded_groups = 0
      @load_walks = 0
      # Microseconds the clock is moved on each time a state is put back (see go).
      @ahead = 0
      # What the step properties read in each state, by the state's id. Kept only by
      # the process that read it: another one reads again.
      @sights = {}
    end

    def run
      @started = now
      @boot.each { |note| problem(:boot, note) }
      problem(:load_clock, loaded_by_another_clock) if @definition.clock && @load_clock.any?
      absorb(in_child("탐색") { explore_world })
      # (What setup was given at random in the search, it is given in every
      # process that begins the world again - see Tokens.)
      @runtime.setup_script = @setup_drawn
      if @closed && @problems.empty? && !@troubled
        absorb(in_child("재확인") { audit_world })
        audit_loads if @audited
        audit_fresh_starts if @audited
        audit_paces if @audited
        audit_late_starts if @audited
        audit_seconds if @audited
        audit_stamps if @audited
      end
      confirm
      pursue
      result
    end

    private
      # ---- one process for each piece of work --------------------------------

      def in_child(what)
        Child.run(what, database: @database) { with_runtime { yield } }
      end

      def with_runtime
        Runtime.current = @runtime
        watchdog = watch_for_stuck_blocks
        # The watchdog may only interrupt a block of the proof (see Runtime#unit),
        # never the engine while it reads or restores the database.
        Thread.handle_interrupt(Stuck => :never) do
          @runtime.watch { yield }
        ensure
          dismiss(watchdog)
        end
      ensure
        Runtime.current = nil
        @clock.release
      end

      def absorb(found)
        found.each { |name, value| instance_variable_set(:"@#{name}", value) }
      end

      # ---- exploring ---------------------------------------------------------

      def explore_world
        @index = {}
        @beyond = {}
        @action_stats = Hash.new { |hash, name| hash[name] = Result::ActionStats.new(0, 0, 0, 0, 0, 0) }
        @loading = loading
        guarded { explore }
        note_unseen
        {
          loaded: @loading.dup.freeze, setup_loads: @setup_loads, load_marks: @load_marks,
          nodes: @nodes, outside: @beyond.values, beyond: @beyond, transitions: @transitions, steps: @steps, problems: @problems,
          candidates: @candidates, witnesses: @witnesses, check_errors: @check_errors, cut: @cut,
          job_classes: @job_classes, scheduled_jobs: @scheduled_jobs, stamped_ids: @clock.ids, action_stats: {}.merge(@action_stats),
          closed: @closed, stopped: @stopped, complete_depth: @complete_depth, initial_rows: @initial_rows,
          root: @root, troubled: @runtime.troubled?, cache_users: @runtime.cache_users,
          shape_count: @shapes&.size, limited: @limited, clock_peak: @clock.peak, least_written: @runtime.least_written,
          setup_drawn: @runtime.setup_script
        }
      end

      # The constants the app's autoloaders load from here on, in the order they
      # load them (the list grows as they do).
      def loading
        names = []
        Rails.autoloaders.each { |loader| loader.on_load { |name, _value, _file| names << name } }
        names
      end

      # A process that is put into a state, rather than brought there step by step,
      # has loaded less of the app than any process that got there by itself: a
      # mail can wait on the queue in a process that has never loaded the mailer.
      # No real process is ever like that, and code that asks what is loaded
      # (descendants, subclasses - Rails' own assert_enqueued_emails does) answers
      # differently there. So such a process first loads the classes the search had
      # loaded by its end - by name, so that each brings along what it needs, and
      # at the state the process starts from (a class body may read the database).
      # The caller goes to its state again afterwards, in case loading wrote something.
      #
      # Only these processes do this. The ones that run a counterexample from the
      # very start load code as any process of the app does: when it is first used.
      # (in words, for the report) Classes of the app read the clock while they
      # were loaded, and the proof starts its world at a time of its own.
      def loaded_by_another_clock
        places = @load_clock.uniq
        "앱의 클래스(나 초기화 코드)가 로드되면서 시계를 읽었습니다(#{places.first(3).join(", ")}#{" 외 #{places.size - 3}곳" if places.size > 3}). " \
          "그때는 이 증명의 세계가 시작되기 전이어서 실제 시계를 읽었고, 그 값은 이 증명이 clock으로 정한 시각" \
          "(#{@instant.utc.strftime("%Y-%m-%d %H:%M:%S UTC")})의 것이 아닙니다. 클래스가 간직한 값과 세계의 시각이 어긋난 채로 탐색하게 되므로, " \
          "이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. 쓸 때마다 읽도록 블록으로 미루면 확인할 수 있습니다" \
          "(예: inclusion: { in: ->(record) { 1900..Date.current.year } }). 실제 앱에서도 그 값은 프로세스가 시작한 때에 멈춰 있습니다."
      end

      def load_like_the_search
        @loaded.each { |name| Object.const_get(name) }
      rescue ::LoadError, ::NameError => error
        raise Unsupported, "탐색 때 로드된 코드를 다른 프로세스에서 다시 로드하지 못했습니다(#{error.class}: #{error.message.to_s[0, 200]}). " \
          "코드를 로드하는 일이 그때그때 다르게 끝나면, 같은 상태에서 다시 실행해 확인할 수 없습니다."
      end

      def explore
        root = begin_world or return
        queue = [root]
        until queue.empty?
          node = queue.first
          return if out_of_budget?(node)

          queue.shift
          return unless expand(node, queue)
        end
        @closed = true
        @complete_depth = @nodes.map(&:depth).max || 0
      end

      # Once something is found, the developer needs it now, not after the rest of
      # a (possibly much larger, because broken) world has been searched.
      def found_something?
        return false if @keep_going

        if @candidates.any?
          @stopped ||= "성질이 깨지는 경우가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going)"
        elsif @problems.any? || beyond_chance?
          @stopped ||= "문제가 생겨서 탐색을 멈췄습니다(이 뒤의 걸음에서 성질이 깨지는지까지 보려면 --keep-going)"
        else
          return false
        end
        true
      end

      # Has the app done something the search cannot follow - other than draw a
      # number? A draw alone does not stop the search: nothing will be called
      # proved in such a world, but an execution that breaks whatever is drawn is
      # still to be found, and what the search finds counts only once it has shown
      # in twenty runs from scratch (see keeps_showing).
      def beyond_chance?
        @runtime.unexplorable_jobs.any? || @runtime.unseen.any? { |kind, _| kind != :chance }
      end

      def begin_world
        first = build_initial_state
        @setup_loads = @loading.size
        earlier = @database.snapshot
        around = @runtime.scene
        second = build_initial_state
        unless first == second
          # (Where setup asked the database for the time, that is what differs,
          # and the problem that is noted for it says what can be done.)
          advice =
            if @runtime.unseen.key?(:database_clock)
              "setup에서 앱이 데이터베이스에게 지금 시각을 물었고, 그 시각은 실행할 때마다 다릅니다(아래에 적힌 문제)."
            else
              "무작위 값(SecureRandom, has_secure_token, has_secure_password의 salt)이나 실제 시각에 기대는 값은 setup에서 정해진 값으로 적어 주세요."
            end
          problem(:setup,
            "setup이 실행할 때마다 다른 상태를 만듭니다.#{unlike_states(earlier, @database.snapshot, around, @runtime.scene)} " \
            "#{advice}#{only_tokens(earlier, around)}")
          return nil
        end

        @root = first
        snapshot = @database.snapshot
        @initial_rows = snapshot.row_counts
        case (answer = ask_bounds)
        when :inside
          root = add_node(snapshot, first, nil, nil)
          inspect_state(root)
          found_something? ? nil : root
        when nil then nil
        else
          problem(:bound, "시작 상태가 이미 범위 #{@properties[answer].description.inspect} 밖입니다. 이대로는 확인할 세계가 없습니다.")
          nil
        end
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if Runtime.passes_through?(error)

        error = error.error if error.is_a?(Minitest::UnexpectedError)
        problem(:setup, "setup이 실패했습니다: #{error.class}: #{error.message}#{@runtime.hint(error)}")
        nil
      end

      def build_initial_state
        @runtime.start(@instant)
        state_key(@database.snapshot)
      end

      # See Runtime#state_key.
      def state_key(snapshot)
        @runtime.state_key(snapshot)
      end

      # Takes every step out of +node+. Returns false if exploring must stop.
      def expand(node, queue)
        go(node)
        sights = sights_at(node)
        steps = list_steps(node) or return false
        @steps[node.id] = steps

        steps.each do |step|
          return false if out_of_budget?(node)

          go(node)
          @load_marks << @loading.size
          outcome = @runtime.perform(step, weigh: false)
          snapshot = @database.snapshot
          key = state_key(snapshot)
          transition = Transition.new(node.id, step, outcome, key)
          @transitions << transition
          note_job(step)

          stats = @action_stats[step.label]
          stats.runs += 1
          stats.assertions += outcome.assertions.to_i
          stats.changed += 1 if key != node.key
          left = rehearse?(stats) ? Outside.new(snapshot, @clock.reading, @runtime.scene, nil) : nil

          if outcome.completed?
            return false unless arrive(node, step, snapshot, key, stats, queue, outcome, sights)
          else
            cut_short(node, step, outcome, stats)
          end
          rehearse(node, transition, left) if left

          report_progress
          if found_something?
            @complete_depth = node.depth
            return false
          end
        end
        true
      end

      # The second run tells whether a step does the same thing every time it is
      # taken, but only a search that came to an end gets one - and a step that
      # writes down something new each time (a random value, the real clock) makes
      # a world that never ends. So the search takes some steps twice on the spot:
      # the first few of every kind, and one now and then after that. What it finds
      # is said within a second instead of when the budget has run out.
      def rehearse?(stats)
        taken = @transitions.size
        stats.runs <= REHEARSALS || (taken & (taken - 1)).zero?
      end

      # +left+ is the world as the step left it the first time.
      def rehearse(node, transition, left)
        return if @runtime.troubled? || @problems.any? { |existing| existing.kind == :unrepeatable }

        go(node)
        outcome = again(transition, sights_at(node))
        return if outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key

        unrepeatable(node, transition, outcome, left)
      end

      # Takes the step of +transition+ once more, from the state the world is in,
      # and asks the step properties about it if they were asked the first time.
      def again(transition, sights = nil)
        @runtime.perform(transition.step, fresh_job_id: true, sights: sights, weigh: !transition.outcome.held.nil?)
      end

      # What the step properties read in +node+, the state the world is in.
      def sights_at(node)
        @sights[node.id] ||= @runtime.sights
      end

      # The step led to a state inside the bounds, so the step properties are asked
      # about it. (A step that leaves the bounds is counted and not judged, like the
      # state it leads to.)
      def weigh(node, step, outcome, sights)
        return unless sights

        outcome.held = @runtime.compare(sights)
        outcome.held.each do |number, status, message, location|
          next if status == :true || @candidates.key?(number) || @check_errors.key?(number)

          (status == :false ? @candidates : @check_errors)[number] = Finding.new(path_to(node) + [step], message, location)
        end
      end

      # The step ran to its end; this is where it led. Returns false if exploring
      # must stop.
      def arrive(node, step, snapshot, key, stats, queue, outcome, sights)
        if @index.key?(key)
          weigh(node, step, outcome, sights)
          return true
        end

        outside = @beyond[key]
        if outside.nil?
          case (answer = ask_bounds)
          when :inside
            target = add_node(snapshot, key, node, step)
            queue << target
            weigh(node, step, outcome, sights)
            @sights[target.id] = @runtime.last_sights if sights
            inspect_state(target)
            return true
          when nil then return false
          else outside = @beyond[key] = Outside.new(snapshot, @clock.reading, @runtime.scene, answer)
          end
        end

        # Outside the declared bounds: the run is counted, its end is not judged.
        stats.cut += 1
        @cut[@properties[outside.bound].description] += 1
        true
      end

      # The step did not run to its end. Wherever it started, that is something to
      # report. What it left behind is not a state the app was shown to reach by
      # itself (the block was cut off in the middle), so that state is neither
      # judged nor explored from.
      def cut_short(node, step, outcome, stats)
        kind = outcome.kind
        kind = :raised if kind == :failed && step.is_a?(Runtime::JobStep) # an assertion library used inside a job
        path = path_to(node) + [step]
        case kind
        when :failed
          stats.failed += 1
          @candidates[[:action, step.action]] ||= Finding.new(path, outcome.message, outcome.location)
        when :raised
          stats.raised += 1
          problem(:raised, raised_message(step, outcome), path) unless @problems.any? { |existing| existing.kind == :raised }
        else
          return if @problems.any? { |existing| existing.kind == :unrepeatable }

          problem(:unrepeatable, "이 상태에서 나열한 걸음을 실행할 수 없었습니다: #{step} (#{outcome.message}).", path)
        end
      end

      def raised_message(step, outcome)
        where = outcome.location ? " (#{outcome.location})" : ""
        if outcome.error == "skip"
          "#{step}: #{outcome.message}#{where}."
        elsif step.is_a?(Runtime::JobStep)
          "예외로 끝난 작업: #{step} — #{outcome.error}: #{outcome.message}#{where}. " \
            "실패한 작업을 실제 큐가 다시 시도할지는 Proven이 알 수 없습니다. 작업 안에서 처리하거나 retry_on / discard_on으로 정해 주세요."
        elsif outcome.own
          "예외로 끝난 행동: #{step} — #{outcome.error}: #{outcome.message}#{where}. " \
            "증명의 블록이 부른 이름을 증명이 모릅니다(오타이거나, 정의하지 않은 도우미입니다). 앱이 한 일이 아니므로 반례로 삼지 않습니다: " \
            "증명 파일을 고쳐 주세요."
        else
          "예외로 끝난 행동: #{step} — #{outcome.error}: #{outcome.message}#{where}. " \
            "일어나도 되는 예외라면 행동 블록 안에서 rescue 하거나 assert_raises로 받으세요. 일어나면 안 되는 예외라면 그것이 버그입니다: " \
            "예외가 나는 코드를 assert_nothing_raised { ... }로 감싸면, 깨지는 실행을 처음부터 다시 실행해 확인하고 반례로 보고합니다. " \
            "예외로 끊긴 실행이 남긴 상태는 확인하지 않습니다."
        end
      end

      def note_job(step)
        return unless step.is_a?(Runtime::JobStep)

        name = step.job["job_class"]
        @job_classes << name unless @job_classes.include?(name)
        @scheduled_jobs = true if step.job["scheduled_at"]
      end

      def list_steps(node)
        @runtime.steps
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if Runtime.passes_through?(error)

        problem(:arguments, "행동의 인자를 나열하다 실패했습니다: #{error.class}: #{error.message}", path_to(node))
        nil
      end

      # The properties of one kind, each with its number.
      def properties(kind)
        @properties.each_with_index.select { |property, _| property.kind == kind }
      end

      # Asks every property about the state the database is in right now.
      def inspect_state(node)
        properties(:always).each do |property, number|
          next if @candidates.key?(number) || @check_errors.key?(number)

          check = @runtime.check(property)
          node.answers << [number, check.status]
          case check.status
          when :false then @candidates[number] = Finding.new(path_to(node), check.message, check.location)
          when :error then @check_errors[number] = Finding.new(path_to(node), check.message, check.location)
          end
        end

        properties(:sometimes).each do |property, number|
          next if @witnesses.key?(number) || @check_errors.key?(number)

          check = @runtime.check(property)
          node.answers << [number, check.status]
          case check.status
          when :true then @witnesses[number] = Finding.new(path_to(node), nil, nil)
          when :error then @check_errors[number] = Finding.new(path_to(node), check.message, check.location)
          end
        end
      end

      # :inside, the number of the bound that leaves the current state out, or nil
      # if a bound gave no answer (which is then a problem).
      def ask_bounds
        properties(:bound).each do |bound, number|
          check = @runtime.check(bound)
          case check.status
          when :false then return number
          when :error
            problem(:bound, "범위 #{bound.description.inspect}: #{check.message} (#{check.location})")
            return nil
          end
        end
        :inside
      end

      # +key+ was taken right after the step, before any check block ran.
      def add_node(snapshot, key, parent, step)
        node = Node.new(@nodes.size, snapshot, @clock.reading, @runtime.scene, key, parent&.id, step, parent ? parent.depth + 1 : 0, [])
        @nodes << node
        @index[node.key] = node
        (@shapes ||= {})[@runtime.shape_key(snapshot)] = true
        node
      end

      # Puts the world back into +state+ (a Node or an Outside): rows, clock, scene.
      # In the second run, the browser may be one whose tokens were drawn anew (see
      # redraw_tokens).
      def go(state)
        @database.restore(state.snapshot)
        @clock.put(state.clock)
        @clock.skip(@ahead) if @ahead.positive?
        scene = state.scene
        if @variants && state.is_a?(Node) && @variants.key?(state.id)
          scene = Runtime::Scene.new(scene.jobs, scene.variables, @variants[state.id], scene.ambient)
        end
        @runtime.scene = scene
      end

      def path_to(node)
        steps = []
        while node&.step
          steps.unshift(node.step)
          node = @nodes[node.parent]
        end
        steps
      end

      def out_of_budget?(node)
        reason =
          if @nodes.size > @budget[:states]
            "상태 #{@budget[:states]}개 한도에 닿았습니다"
          elsif elapsed >= @budget[:seconds]
            "시간 한도 #{format_seconds(@budget[:seconds])}초에 닿았습니다"
          end
        return false unless reason

        @stopped = reason
        @limited = true
        @complete_depth = node.depth
        true
      end

      # A block that never comes back would otherwise hold the run forever: the
      # budget is only looked at between steps. So a block that alone takes longer
      # than the whole time budget is interrupted, and the run ends without a verdict.
      def watch_for_stuck_blocks
        main = Thread.current
        limit = @budget[:seconds]
        Thread.new do
          Thread.current.name = "proven watchdog"
          Thread.current.report_on_exception = false
          loop do
            sleep((limit / 4.0).clamp(0.05, 1.0))
            since = @runtime.busy_since
            next unless since && now - since > limit

            main.raise(Stuck,
              "블록 하나가 시간 한도 #{format_seconds(limit)}초를 넘겨도 끝나지 않아 중단했습니다(#{@runtime.busy_with}). " \
              "끝나지 않는 실행이 있으면 모든 경우를 확인할 수 없습니다.")
          end
        end
      end

      # Called with interrupts still held back: one that was sent just as the last
      # block ended is let in here, and goes no further.
      def dismiss(watchdog)
        watchdog.kill
        watchdog.join
        Thread.handle_interrupt(Stuck => :immediate) { Thread.pass }
      rescue Stuck
        nil
      end

      # ---- running everything again ------------------------------------------

      # A proof by exhaustion is only as good as the assumption that running a step
      # in a state always does the same thing. So every step is run a second time
      # and must end exactly as it did the first time; and every check is asked
      # again, and must give the same answer.
      #
      # The second run differs from the first in two ways. It happens in a process
      # that has run nothing yet - not even setup - so whatever the search left in
      # memory is not there. And it goes through the world in the opposite order, so
      # whatever this run leaves in memory is left by other steps, in other states.
      # State that hides outside the database (a memoized value, a class variable),
      # and code that depends on chance or on the real clock, show up as a
      # difference between the two.
      #
      # A tiny world gives chance too few opportunities to show itself, so it is
      # gone through several times, until at least MINIMUM_RECHECKS were done.
      def audit_world
        guarded { audit }
        note_unseen
        { rechecked: @rechecked, rechecked_checks: @rechecked_checks, audited: @audited, problems: @problems,
          troubled: @runtime.troubled?, redrawn: @redrawn, anew: @anew }
      end

      def audit
        deadline = @budget[:seconds] * 2
        go(@nodes.first)
        load_like_the_search
        keep_pace(AUDIT_PACE)
        # (Where a rest ends just as a limit is up, the search let the limit be
        # first. This run lets the rest be first: see Clock#ties.)
        @clock.ties = :sleeper
        go(@nodes.first)
        @audited = redraw_tokens(deadline) && audit_steps(deadline) && audit_listings(deadline) && audit_answers(deadline) &&
          audit_setup && audit_tokens(deadline)
      end

      # From here on the clock of this process moves on +stride+ microseconds at
      # each reading and is put +ahead+ microseconds of every state it is put back
      # into (or of the start, where a run begins with setup). +gap+ more
      # microseconds pass before every step.
      def keep_pace(pace, gap = 0)
        @clock.stride, @ahead = pace
        @clock.lead = @ahead
        @runtime.gap = gap
      end

      # From here on this process lives in +manner+ (see MANNERS).
      def keep_manner(manner)
        kind, amount, start = manner
        if kind == :apart
          @runtime.wait = amount
          Timeline.around = @instant.to_i
          return unless start.is_a?(Integer)

          @began = @instant + (start - @instant.to_i)
          @clock.origin = start
        else
          @clock.lead = amount
        end
      end

      # The manner in which the real execution +path+ is lived through. Where
      # the pursuit sets the clock for each execution (see suspected_manner), that
      # is at such a second that the last step of this one comes right after a
      # whole minute has begun, and the step before it right before: the manner
      # then says in which second the execution begins.
      def manner_for(path)
        return @manner unless @manner && @manner[2] == :aligned && path.any?

        [*@manner.first(2), @instant.to_i + minute_shift(path.size - 1)].freeze
      end

      # Runs the block at the usual pace: what comes out differently there, too,
      # is not a matter of pace.
      def at_the_usual_pace
        pace = [@clock.stride, @ahead]
        gap = @runtime.gap
        keep_pace(USUAL_PACE)
        yield
      ensure
        keep_pace(pace, gap)
      end

      # Rails draws a session id and a CSRF token at random, and the search took two
      # browsers that differ in nothing else for one and the same browser (see
      # Runtime#meaning). That is right only if the app makes nothing of which
      # token it is. So where browsers carry such tokens, the second run gives every
      # state a browser whose tokens were drawn anew - by taking, from the start,
      # the steps that first led to that state - and takes every step from those.
      # An app that writes a token down somewhere (a row, another cookie), or
      # compares it with one it kept, then ends some step differently.
      def redraw_tokens(deadline)
        return true unless @nodes.any? { |node| node.scene.browser&.tokens&.any? }

        root = @nodes.first
        variants = { root.id => root.scene.browser }
        if root.scene.browser&.tokens&.any?
          return false unless audit_setup # setup once more: the browser it leaves has new tokens

          variants[root.id] = @runtime.scene.browser
        end
        @variants = variants
        edges = @transitions.to_h { |transition| [[transition.from, transition.step.key], transition] }
        @nodes.drop(1).each do |node|
          return false if audit_out_of_time?(deadline)

          parent = @nodes[node.parent]
          transition = edges.fetch([parent.id, node.step.key])
          go(parent)
          outcome = again(transition)
          unless outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == node.key
            unrepeatable(parent, transition, outcome)
            return false
          end
          @variants[node.id] = @runtime.scene.browser
        end
        @redrawn = @nodes.count { |node| @variants[node.id]&.tokens != node.scene.browser&.tokens }
        true
      end

      # The step ended differently the second time. Says so, and why if that can be told.
      def unrepeatable(node, transition, outcome, left = nil)
        differently = unlike(transition, outcome, left)
        if only_the_pace_differs?(node, transition)
          problem(:pace,
            "#{pace_text} 같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}.#{differently} #{DISTANCE}",
            path_to(node) + [transition.step])
        elsif only_the_tie_differs?(node, transition)
          problem(:deadline, "#{tie_text(@clock.tied)} 같은 상태에서 같은 걸음을 두 가지로 실행했더니 결과가 달랐습니다: #{transition.step}.#{differently} #{TIED}",
            path_to(node) + [transition.step])
        elsif @variants && only_tokens_differ?(node, transition)
          problem(:unrepeatable,
            "브라우저의 세션 id·CSRF 토큰만 새로 뽑은 것으로 바꿔서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}.#{differently} " \
            "앱이 세션 id(session.id)나 CSRF 토큰을 어딘가에 적어 두거나, 적어 둔 것과 비교하고 있습니다. Rails가 무작위로 뽑는 이 값들을 " \
            "Proven은 '어느 값이든 상관없는 것'으로 보고 상태를 합치는데, 이 앱에서는 그렇지 않습니다. 그래서 탐색이 본 것을 믿을 수 없습니다.",
            path_to(node) + [transition.step])
        else
          problem(:unrepeatable,
            "같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}.#{differently} " \
            "실행할 때마다 달라지는 코드(무작위 값, 실제 시각)나 DB 밖에 남는 상태(메모이제이션, 클래스 변수, 캐시)가 있으면 " \
            "모든 경우를 다 봤다고 말할 수 없습니다.#{written_by_hand(differently)}#{only_tokens_after(transition, left)}",
            path_to(node) + [transition.step])
        end
      end

      # A word for the developer whose world differs from one run to the next in
      # nothing but values made of random bytes: there is a way to have it proved.
      # +rows+ and +scene+: the world as it was the other time; the world as it
      # stands is this time's. (Nothing is said where the proof says opaque_tokens
      # already, or where anything else differs.)
      def only_tokens(rows, scene)
        return "" if @definition.tokens || rows.nil? || scene.nil?

        pairs = [{}, {}]
        return "" if @runtime.apart_from_tokens(@database.snapshot, rows, scene, pairs) || pairs.first.empty?

        " 달라진 것은 무작위로 만든 긴 값(토큰, 비밀번호의 솔트 같은 것) #{Tokens.count(pairs)}개뿐입니다. 앱이 그런 값의 내용을 보고 다르게 동작하지 " \
          "않는다면, 증명에 opaque_tokens 한 줄을 적어 그렇게 가정하고 증명할 수 있습니다(README의 '무작위로 만든 값')."
      rescue StandardError
        ""
      end

      # (+left+: the world the step led to the first time, where the caller has it.)
      def only_tokens_after(transition, left)
        left ||= (@arrivals ||= @nodes.to_h { |known| [known.key, known] })[transition.key] || @beyond[transition.key]
        left ? only_tokens(left.snapshot, left.scene) : ""
      end

      # A word on the one case in which a world that keeps nothing hidden ends up
      # here: the only thing that differed is the order of times within a second,
      # and somebody wrote a fraction of a second down by hand. The clock knows its
      # own times from the others by their value alone, so a time written down as
      # "...00.000002" passes for the clock's second reading where the clock happens
      # to have read twice, and for itself where it has not.
      def written_by_hand(differently)
        least = @runtime.least_written
        return "" unless least && differently.include?("같은 초 안에 있는 시각들의 앞뒤 순서")

        " (달라진 것이 시각들의 앞뒤 순서뿐이고, 이 세계에는 초 아래 자리까지 직접 적어 넣은 시각이 있습니다 - 가장 작은 것이 " \
          "0.#{least.to_s.rjust(6, "0")}초. 그 값이 마침 Proven의 시계가 그 걸음에서 내준 값과 같으면, 시계가 준 시각인지 적어 넣은 " \
          "시각인지를 값만으로는 구별하지 못합니다. 숨은 상태가 없는 앱이라면 이것이 원인입니다: 그 시각을 초 단위로 적거나 Time.current에서 " \
          "만들어 쓰면 사라집니다.)"
      end

      # The step did not end as in the search. Does it when, where a rest ends just
      # as a limit is up, the limit is first again, as it was in the search?
      def only_the_tie_differs?(node, transition)
        return false unless @clock.ties == :sleeper && @clock.tied

        begin
          @clock.ties = :limit
          as_in_the_search?(node, transition)
        ensure
          @clock.ties = :sleeper
        end
      end

      def tie_text(place)
        "제한 시간(Timeout.timeout)이 다 되는 순간과 그 안에서 쉬던 sleep이 끝나는 순간이 정확히 같습니다(#{relative(place.to_s)}). 실제 앱에서는 " \
          "둘 중 어느 쪽이 먼저인지가 실행마다 다를 수 있습니다: 제한 시간이 먼저면 sleep에서 끊기고, sleep이 먼저면 그 뒤의 코드가 " \
          "다음에 쉴 때까지(또는 블록 끝까지) 더 실행됩니다."
      end

      TIED = "어느 쪽이 먼저냐에 따라 달라지는 일을 Proven이 한 가지로 정할 수는 없어서, 여기서 나온 결과는 증명으로도 반례로도 삼지 않습니다. " \
             "쉬고 난 뒤에 하는 일이 상태를 바꾸지 않게 하거나(그러면 두 경우의 결과가 같습니다), 쉬는 시간의 합이 제한 시간과 같아지지 " \
             "않게 하면(2초씩 쉬는 곳의 제한 시간을 4초가 아니라 5초로) 확인할 수 있습니다."
      private_constant :TIED

      # With the browser the search itself had, does the step end as it did then?
      def only_tokens_differ?(node, transition)
        return false if @variants[node.id].equal?(node.scene.browser)

        variants = @variants
        @variants = nil
        as_in_the_search?(node, transition)
      ensure
        @variants = variants
      end

      # Does the step, taken once more from +node+, end as it did in the search -
      # where it ended, and what every check says there?
      def as_in_the_search?(node, transition)
        go(node)
        outcome = again(transition, sights_at(node))
        outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key &&
          !(outcome.completed? && changed_on_arrival(transition.key))
      end

      # The step did not end as in the search. At the pace of the search it does,
      # and at this one it does not, however often it is tried: then it is the pace.
      # (Tried once each way, a step that depends on chance would pass for one that
      # depends on the pace.)
      def only_the_pace_differs?(node, transition)
        return false if [@clock.stride, @ahead] == USUAL_PACE && @runtime.gap.zero?
        return false unless at_the_usual_pace { as_in_the_search?(node, transition) }

        2.times.none? { as_in_the_search?(node, transition) }
      end

      def pace_text
        gap = @runtime.gap.positive? ? "걸음마다 그 앞에 #{with_commas(@runtime.gap)}마이크로초를 두고, " : ""
        ahead = @ahead.positive? ? "(#{@ahead}마이크로초 어긋나게) " : ""
        "#{gap}시계가 한 번 읽을 때마다 흐르는 시간을 1마이크로초에서 #{with_commas(@clock.stride)}마이크로초로 #{ahead}바꿔서"
      end

      # The check that answers differently in the world as it stands than it did in
      # the state of the search with the key +key+; nil if none does, or if that is
      # no state the search kept.
      def changed_on_arrival(key)
        target = (@arrivals ||= @nodes.to_h { |node| [node.key, node] })[key] or return nil

        changed_answer(target, Runtime::NOTHING)
      end

      # Last of all, in a process that by now has been through the whole world.
      def audit_setup
        return true if build_initial_state == @root

        if at_the_usual_pace { build_initial_state == @root } && build_initial_state != @root
          problem(:pace,
            "#{pace_text} setup을 다시 실행했더니 시작 상태가 처음과 달랐습니다." \
            "#{unlike_states(@nodes.first&.snapshot, @database.snapshot, @nodes.first&.scene, @runtime.scene)} #{DISTANCE} " \
            "(setup이 초 아래 자리까지 손으로 적은 시각을 넣는다면, 그 값이 마침 시계가 그때까지 내준 값과 겹쳐서 구별하지 못한 것일 수 있습니다. " \
            "초 단위로 적거나 Time.current에서 만들어 쓰세요.)")
          return false
        end

        problem(:unrepeatable,
          "다른 프로세스에서 setup을 다시 실행했더니 시작 상태가 처음과 달랐습니다." \
          "#{unlike_states(@nodes.first&.snapshot, @database.snapshot, @nodes.first&.scene, @runtime.scene)} " \
          "실행할 때마다 달라지는 코드나 DB 밖에 남는 상태가 있으면 모든 경우를 다 봤다고 말할 수 없습니다.")
        false
      end

      # The second run still has a single history: whatever the app keeps in memory,
      # it worked out in whichever state came first. So states spread over the whole
      # world (all of them, in a small one) are each gone through once more by a
      # process that has done nothing else, as if the app had just been started in
      # that state: the checks are asked, the steps listed, and every step that
      # leads out of the state is taken - beginning with another one each time.
      def audit_fresh_starts
        outgoing = @transitions.group_by(&:from)
        slow = slow_pace(@clock_peak, 1)
        spread(@nodes, sample_size).each_with_index do |node, turn|
          if audit_out_of_time?(@budget[:seconds] * 2)
            @audited = false
            break
          end

          pace, gap = turn.odd? && slow ? [[slow[0], 1], slow[1]] : [FRESH_PACE, 0]
          found, runs = in_child("재확인") { fresh_start(node, (outgoing[node.id] || []).rotate(turn), pace, gap) }
          if found.empty?
            @fresh_starts += 1
            @fresh_runs += runs
          else
            found.each { |problem| problem(problem.kind, problem.message, problem.path) }
            @audited = false
            break
          end
        end
      end

      FRESH = "아무것도 실행하지 않은 새 프로세스를 이 상태에서 시작했더니(코드는 탐색 때만큼 로드한 뒤), "
      KEPT_IN_PROCESS = "프로세스 안에 남는 상태(메모이제이션, 클래스 변수, 전역 설정)에 따라 앱이 다르게 동작합니다. " \
        "setup이 DB 밖의 것(ENV, 설정, 클래스 변수)을 바꾸고 있다면 증명 파일의 최상위에서 바꾸세요."

      DISTANCE = "앱이 두 시각 사이의 거리(마이크로초)나 초 아래 숫자 자체에 기대고 있습니다. Proven은 시각을 '몇 초인가'와 " \
        "'둘 중 어느 쪽이 먼저인가'로만 구별하므로, 그런 코드가 있는 세계는 다 봤다고 말할 수 없습니다."

      # How many states of the world are gone through one by one: all of a small
      # world, and of a larger one FRESH_STARTS and one in FRESH_SHARE of the rest.
      def sample_size
        [@nodes.size, FRESH_STARTS].min + ([@nodes.size - FRESH_STARTS, 0].max / FRESH_SHARE)
      end

      # ---- random bytes drawn anew -----------------------------------------------

      # For a proof that says opaque_tokens. The search gave every step the same
      # random bytes each time it took it, and so did everything above: that rests
      # on the app making nothing of which bytes they are. Here the whole world is
      # gone through again with bytes drawn anew (see world_anew) - a small world
      # three times, a larger one twice, a very large one once (see ANEW_PASSES).
      #
      # What passes for a value made of random bytes must be another value every
      # time: one that came out as in the search one time and otherwise the next,
      # or the same both times, is one of a few values the app chooses between by
      # what the bytes say.
      #
      # This tries a few other sets of bytes. An app that does something else for
      # one value in a thousand is not found out by it, and one that goes one of
      # two ways by a single value gets through one time in two for each pass:
      # what is proved in such a world is proved on the proof's word that there
      # is no such thing, and is reported as that.
      def audit_tokens(deadline)
        return true unless @definition.tokens
        # (First of all, what the values are made of: see audit_asks.)
        return false unless audit_asks(deadline)

        @runtime.fresh_tokens = true
        wanted = ANEW_PASSES.find { |size, _| @transitions.size <= size }&.last || ANEW_BEYOND
        counts = nil
        redrawn = 0
        became = []
        took = 0
        seen = {}
        @sighted = {}
        @owed = {}
        wanted.times do |pass|
          # (Beyond the first two, the world is gone through only while that
          # leaves the rest of what is still to be done its half of the time.)
          break if pass >= ANEW_AT_LEAST && elapsed + took > deadline / 2

          began = elapsed
          # (What the search's values were the times before is kept: it tells
          # which of their bytes differ at all - see Tokens.values.)
          pairs = [seen.dup, {}]
          @images = {}
          counted = world_anew(deadline, pairs, pass.zero?) or return false
          seen = Tokens.seen(pairs)
          took = elapsed - began
          counts ||= counted.merge(values: Tokens.count(pairs))
          redrawn += counted[:redrawn]
          became << @images
        end
        return false unless new_each_time?(became)

        @anew = counts.merge(passes: became.size, redrawn: redrawn, owed: @owed.size, few: @few)
        true
      ensure
        @runtime.fresh_tokens = false
        @images = @sighted = @cells = @owed = @placed = nil
      end

      # ---- random bytes asked for in small portions --------------------------------

      # For a proof that says opaque_tokens. A value made of random bytes is
      # unlike every other only if enough of them went into it, however long it
      # is written: the digest of a four-letter code is one of 65,536. The bytes
      # are handed out by Proven, so it is known in what portions each step asked
      # for them (see Tokens.asks) - and a portion that cannot tell Tokens::LEAST
      # bits (SecureRandom.hex(2), alphanumeric(6)) is no token by itself.
      #
      # What becomes of such a portion is tried. Setup, and every step of the
      # search that was handed one, is taken again from the state the search took
      # it from: once with the bytes it was handed, and then with a small portion
      # drawn anew and every other byte as it was. What differs between the two
      # hangs on that portion.
      #
      # A value may hang on several (three times four letters), and then it can
      # tell what they can between them. So where the small portions of a step
      # could tell enough between them, each is drawn anew by itself; where they
      # could not, all at once. A value that hangs on small portions which cannot
      # tell enough is a problem: it is no value unlike every other, and what the
      # app does when two of them are the same was not seen.
      #
      # That holds whether or not the value hangs on other bytes as well - a
      # short code that is salted before its digest is taken, or sealed with a
      # random IV. Such a value is unlike every other; the code inside it is not,
      # and an app that has the value at all has it to hold a code against.
      #
      # Bytes that are drawn anew are the same as before one time in as many as
      # there are of them. So a portion is drawn anew until something differs, as
      # often as it takes for that not to happen by chance (FEW_TIMES).
      #
      # (What this does not see: a value that was asked for long and then cut -
      # SecureRandom.hex.first(4) - is found out where it is written as it is
      # (see Tokens.values), and not behind a digest.)
      def audit_asks(deadline)
        @few = { steps: 0, runs: 0 }
        variants = @variants
        @variants = nil
        found = made_of_few(@runtime.setup_script) do |script|
          @runtime.other_script = script
          @runtime.start(@instant)
          [@runtime.drawn, nil]
        end
        return few_problem(found, "setup", []) if found

        @transitions.each do |transition|
          next unless transition.outcome.completed? && small_asks(transition.step.drawn).any?
          return false if audit_out_of_time?(deadline)

          node = @nodes[transition.from]
          found = made_of_few(transition.step.drawn) do |script|
            go(node)
            @runtime.other_script = script
            outcome = @runtime.perform(transition.step, weigh: false)
            outcome.completed? ? [outcome.drawn, nil] : [nil, ending(outcome)]
          end
          return few_problem(found, "걸음 #{transition.step}", path_to(node) + [transition.step]) if found
        end
        true
      ensure
        @runtime.other_script = nil
        @variants = variants
      end

      def small_asks(script)
        Tokens.asks(script).select { |_, bits| bits < Tokens::LEAST }
      end

      # How often askings are drawn anew before it is said that nothing hangs on
      # them: until the bytes would have come out the same every time once in
      # 2**Tokens::LEAST at most.
      FEW_TIMES = ->(asked) { (Tokens::LEAST.to_f / asked.map { |_, bits| bits }.min).ceil }

      # (see audit_asks) +script+: what setup, or a step, was handed in the
      # search. The block takes it again with the bytes it is given - those with
      # nil in their place are drawn anew (see Tokens.draw) - and returns [what
      # it was handed, nil] or [nil, how it ended otherwise than it should].
      # Returns nil, or what was found:
      #
      #   region:   where the value stands (see Tokens.regions) ...
      #   laid:     ... in this (see Runtime#laid_out), which is of ...
      #   snapshot: ... these rows
      #   asked:    the small askings it hangs on
      #   alone:    does it hang on nothing else?
      #   ended:    (in place of a region) how the block ended with other bytes
      def made_of_few(script)
        return nil if small_asks(script).empty?

        @few[:steps] += 1
        given = script
        taken = lambda do |anew|
          @few[:runs] += 1
          gone = anew.flat_map(&:first)
          drawn, ended = yield(given.each_with_index.map { |(place, bytes, choosing), index| [place, (bytes unless gone.include?(index)), choosing] })
          drawn ? [@runtime.laid_out(@database.snapshot, @runtime.scene), drawn] : [nil, ended]
        end
        # (What it is handed here may be less than it was in the search: a
        # process that has just begun draws some for itself.)
        first, given = taken.call([])
        return { asked: small_asks(script), ended: given } unless first

        snapshot = @database.snapshot
        few = small_asks(given)
        enough = ->(asked) { asked.sum { |_, bits| bits } >= Tokens::LEAST }
        made_of = {}
        (few.size > 1 && enough.call(few) ? few.map { |asked| [asked] } : [few]).each do |anew|
          next if anew.empty?

          FEW_TIMES.call(anew).times do
            ours, drawn = taken.call(anew)
            return { asked: anew, ended: drawn } unless ours

            regions = Tokens.regions(first, ours)
            next if regions.empty?

            # (Bytes that were asked for otherwise than before say nothing of
            # what hangs on these.)
            told = anew.size > 1 || Tokens.same_but?(given, drawn, anew.first) ? anew : []
            regions.each { |region| (made_of[region] ||= []).concat(told) }
            break
          end
        end
        lacking = made_of.reject { |_, asked| enough.call(asked) }
        return nil if lacking.empty?

        ours, = taken.call(Tokens.asks(given) - few)
        alone = ours ? lacking.select { |region, _| Tokens.same_at?(first, ours, region) } : {}
        region, asked = alone.first || lacking.first
        { region: region, asked: asked.empty? ? few : asked, laid: first, snapshot: snapshot, alone: alone.any? }
      end

      def few_problem(found, what, path)
        asked = found[:asked]
        bits = asked.sum { |_, told| told }
        portions = asked.group_by { |_, told, by| [asked_at(by), told] }.map do |(at, told), same|
          "#{at}에서 받은 #{told.floor}비트#{" #{same.size}개" if same.size > 1}"
        end
        kinds = bits <= 40 ? "#{with_commas((2**bits).round)}가지 가운데 하나라서" : "#{bits.floor}비트뿐이라서"
        unless found[:region]
          problem(:tokens,
            "#{what}을(를), 조금만 받은 무작위 바이트(#{portions.join(", ")})만 새로 뽑아서 다시 실행했더니 다르게 끝났습니다" \
            "(이번에는 '#{found[:ended]}'). 그런 값은 #{kinds} 실제 앱에서 두 개가 같을 수 있는데(48비트부터 '다른 어떤 값과도 다른 " \
            "값'으로 칩니다), 그 값에 따라 걸음이 다르게 끝납니다. #{OPAQUE_BROKEN}",
            path)
          return false
        end

        where, from, upto = found[:region]
        value = Tokens.dig(found[:laid], where)
        value = value.b.byteslice(from..upto).force_encoding(value.encoding) if from && value.instance_of?(String)
        brief = value.inspect
        brief = "#{brief[0, 41]}..." if brief.size > 44
        place = @runtime.token_place(Runtime::LAID_OUT[where.first], where.drop(1), found[:snapshot])
        told =
          if found[:alone]
            "이 값은 무작위 바이트 #{bits.floor}비트(#{portions.join(", ")})만으로 정해집니다: 그것만 새로 뽑아 다시 실행하면 이 값이 달라지고, " \
              "그것은 그대로 두고 나머지 무작위 바이트를 모두 새로 뽑아 다시 실행하면 그대로입니다. #{kinds} 실제 앱에서는 두 값이 겹칠 수 " \
              "있고(48비트부터 '다른 어떤 값과도 다른 값'으로 칩니다), 겹쳤을 때 일어나는 일은 이 탐색이 보지 않았습니다. 값이 길게 적혀 " \
              "있더라도(다이제스트, 암호문) 담긴 것은 그만큼입니다."
          else
            "이 값에는 조금만 받은 무작위 바이트(#{portions.join(", ")})와 넉넉히 받은 다른 무작위 바이트(솔트, IV, 긴 토큰)가 함께 " \
              "들어갑니다: 앞의 것만 새로 뽑아도 이 값이 달라지고, 앞의 것은 그대로 두고 나머지를 새로 뽑아도 달라집니다. 값 자체는 다른 " \
              "값과 겹치지 않겠지만, 그 속에 든 짧은 값(솔트를 쳐서 다이제스트로 만든 코드, 무작위 IV로 암호화한 코드)은 #{kinds} 두 개가 " \
              "같을 수 있습니다(48비트부터 '다른 어떤 값과도 다른 값'으로 칩니다). 앱이 그 값을 풀거나 다시 계산해서 코드를 견준다면, 두 " \
              "코드가 같을 때 일어나는 일은 이 탐색이 보지 않았습니다."
          end
        problem(:tokens,
          "#{what}이(가) 남긴 값 가운데 무작위 바이트를 조금만 받아 만든 것이 있습니다. 있는 곳: #{place}(#{brief}). #{told} " \
          "opaque_tokens의 가정(무작위로 만든 값은 매번 새롭고 다른 어떤 값과도 다르다)을 이 값에는 쓸 수 없어서, 걸음마다 뽑힌 값 " \
          "하나씩만 본 탐색으로는 모든 경우를 봤다고 말할 수 없습니다.",
          path)
        false
      end

      # (in words) Who asked for the bytes that were handed out at +place+ (see
      # Tokens.draw).
      def asked_at(place)
        root = "#{Rails.root}/"
        at = place.to_s.split(" < ").first.to_s
        at.start_with?(root) ? at.delete_prefix(root) : at.split("/").last(3).join("/")
      end

      # How often the world is gone through with bytes drawn anew, by the number of
      # executions the search made: [up to this many, so often]; beyond those,
      # ANEW_BEYOND times - and ANEW_AT_LEAST times whatever the time (the first
      # turns the order of the values round, and it takes a second to tell a
      # value that is new each time from one of a few). A pass takes about as
      # long as the search took. Code that goes one of two ways by a single value
      # drawn in the whole world gets through one pass in two.
      ANEW_PASSES = [[1_000, 7], [5_000, 5]].freeze
      ANEW_BEYOND = 3
      ANEW_AT_LEAST = 2

      # Did every value that passed for one made of random bytes come out as
      # another value in every pass? +became+: for each pass, what the search's
      # values were then - { the search's value => [it, this pass's] } (see
      # keep_values). If not, a problem is noted.
      def new_each_time?(became)
        became.flat_map(&:keys).uniq.each do |value|
          seen = became.filter_map { |images| images[value] }
          again = seen.map { |_, ours| ours.b }.tally.find { |_, times| times > 1 }
          next if seen.size == became.size && again.nil?

          part, where, state = @sighted.fetch(value)
          brief = ->(text) { text.to_s.size > 44 ? "#{text.to_s[0, 41]}...".inspect : text.to_s.inspect }
          how =
            if seen.size < became.size
              "#{became.size}번 가운데 #{seen.size}번만 다른 값이 됐고 #{became.size - seen.size}번은 탐색 때와 같은 값이었습니다"
            else
              "#{became.size}번 가운데 #{again.last}번이 똑같은 값이었습니다(#{brief.call(seen.find { |_, ours| ours.b == again.first }.last)})"
            end
          problem(:tokens,
            "무작위로 만든 값(토큰, 솔트)을 새로 뽑아서 온 세계를 #{became.size}번 더 실행했더니, 탐색 때 #{@runtime.token_place(part, where, state.snapshot)}에 " \
            "있던 값 #{brief.call(seen.first.first)}이(가) #{how}. 무작위 바이트로 만든 값이라면 뽑을 때마다 다른 값이 됩니다: 이 값은 몇 가지 " \
            "가운데 하나로 정해지는 값이고, 그 가운데 어느 것이 되는지가 뽑힌 바이트에 달려 있습니다. opaque_tokens의 가정(무작위로 만든 값의 " \
            "내용에 따라 달라지는 것이 없다)이 이 앱에서는 성립하지 않아서, 걸음마다 뽑힌 값 하나씩만 본 탐색으로는 모든 경우를 봤다고 말할 수 없습니다.",
            state.is_a?(Node) ? path_to(state) : [])
          return false
        end
        true
      end

      # Keeps what the values of the state +state+ of the search were this time
      # (the cells in_reverse left standing), for new_each_time?.
      def keep_values(state)
        (@cells || []).each do |_, theirs, ours, part, where|
          @images[theirs.b] ||= [theirs, ours]
          @sighted[theirs.b] ||= [part, where, state]
        end
        @cells = nil
      end

      # The whole world once more with bytes drawn anew - setup, and then state by
      # state in the order the search found them, each one reached by the step
      # that first led to it, taken from the new state of the one before.
      #
      #   * Each such state must be the search's state but for the values made of
      #     those bytes, and each of those must stand for one value of the search
      #     wherever it turns up, all through the world (see Tokens.unlike).
      #   * A step that led to a state the search had seen before must lead to the
      #     very state that was made anew for that one. (A value the two have in
      #     common was drawn on the way to both, so here it is one value too.)
      #   * Every step must end as it did, every check answer as it did, and the
      #     steps that can be taken must be the ones they were.
      #
      # A step that comes out otherwise is taken once more as the search took it,
      # with the bytes it was given then: if it comes out otherwise that way too,
      # the bytes have nothing to do with it.
      #
      # +pairs+ is filled with which value stood for which (see Tokens.unlike).
      # The first time (+first+), the values are drawn so that their order is the
      # opposite of the search's; after that, so that those are which the first
      # time left as they were (see in_reverse). Returns false if something
      # differed (a problem is noted) or time ran out, and otherwise what was
      # done: { states:, runs:, redrawn:, unturned: }.
      def world_anew(deadline, pairs, first)
        bounds = properties(:bound)
        runs = 0
        @turns = @unturned = 0
        @placed = {}
        @first = first
        root = @nodes.first
        made = {}
        made[root.id] = in_reverse(pairs) do |tried, cells|
          @runtime.start(@instant)
          arrived_anew(root.snapshot, root.scene, root.key, tried, cells) do |text|
            return token_problem("setup이 만든 시작 상태가 #{text}", [])
          end
        end
        keep_values(root)

        outgoing = @transitions.group_by(&:from)
        @arrivals ||= @nodes.to_h { |known| [known.key, known] }
        # What a step is, with the fractions of its times left out: those are the
        # clock's and not what is looked at here. (Which second they lie in stays.)
        # A record it is given is written with its id as the rows keep it: that is
        # the value which stands for another one here, whatever the model makes of
        # it when it hands it out (see Runtime#as_kept).
        # (Where seconds were let pass between the steps - see audit_stamps - its
        # times are left out altogether.)
        form = lambda do |step|
          told = step.is_a?(Runtime::JobStep) ? ["job", step.job] : [step.action.to_s, @runtime.as_kept(step.args.to_a)]
          seconds_apart? ? Timeline.timeless(told) : Timeline.strip(told, [])
        end
        @nodes.each do |node|
          return false if audit_out_of_time?(deadline)

          here, = made.fetch(node.id)
          path = path_to(node)
          go(here)
          if (changed = changed_answer(node, bounds))
            return token_problem("확인 블록 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다. #{OPAQUE_BROKEN}", path)
          end

          go(here)
          listed = @runtime.steps
          known = @steps[node.id]
          # (In any order: the records of a model are listed by their ids, and ids
          # that are drawn anew come in another order.)
          if (trouble = Tokens.unlike_in_any_order(known.map(&form), listed.map(&form), pairs))
            gone = known.find { |step| form.call(step) == trouble[2] }
            told =
              if known.size != listed.size then "탐색 때는 #{known.size}개, 이번에는 #{listed.size}개입니다."
              elsif gone then "탐색 때 나온 걸음 #{gone}에 해당하는 걸음이 이번에는 없습니다."
              else token_trouble([trouble[0], nil, *trouble.drop(1)])
              end
            return token_problem("거기서 할 수 있는 걸음의 목록이 탐색 때와 달랐습니다: #{told} #{CHOSEN_BY_CONTENT}", path)
          end

          (outgoing[node.id] || []).each do |transition|
            # (A step that is given a value made of random bytes is, here, the one
            # that is given the value that stands for it.)
            wanted = form.call(transition.step)
            fits = ->(step) { Tokens.unlike(wanted, form.call(step), [pairs[0].dup, pairs[1].dup]).nil? }
            mine = listed.find(&fits)
            if seconds_apart? && transition.step.is_a?(Runtime::JobStep)
              # (Of the jobs that are the same but for their times, it is the one
              # that stands where the search's stood among them - see step_here.)
              place = known.select { |step| form.call(step) == wanted }.index { |step| step.key == transition.step.key }
              mine = listed.select(&fits)[place.to_i] || mine
            end
            taken = path + [transition.step]
            target = nil
            arrived = in_reverse(pairs) do |tried, cells|
              go(here)
              outcome = @runtime.perform(mine, fresh_job_id: true, weigh: !transition.outcome.held.nil?)
              if (text = ended_otherwise(transition, outcome, tried))
                return false if not_the_bytes?(node, transition)

                return token_problem("걸음 #{transition.step}의 결과가 탐색 때와 달랐습니다.#{text}", taken)
              end
              next nil unless outcome.completed?

              target = @arrivals[transition.key] || @beyond[transition.key] or next nil
              if target.is_a?(Node) && made.key?(target.id)
                before, key = made[target.id]
                next nil if back_at?(before, key)

                text = unlike_states(before.snapshot, @database.snapshot, before.scene, @runtime.scene)
                return false if not_the_bytes?(node, transition)

                return token_problem("걸음 #{transition.step}은(는) 탐색 때 이미 본 상태로 이어졌는데, 이번에는 그 상태(를 새 값으로 다시 만든 것)가 " \
                                     "아니었습니다.#{text} #{OPAQUE_BROKEN}", taken)
              end

              arrived_anew(target.snapshot, target.scene, transition.key, tried, cells) do |text|
                return false if not_the_bytes?(node, transition)

                return token_problem("걸음 #{transition.step}이(가) 이른 상태가 #{text}", taken)
              end
            end
            runs += 1
            next unless arrived

            keep_values(target)
            if target.is_a?(Node) then made[target.id] = arrived
            elsif (changed = changed_answer(target, bounds))
              return token_problem("걸음 #{transition.step} 뒤에 범위 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다. #{OPAQUE_BROKEN}", taken)
            end
          end
        end
        { states: made.size, runs: runs, redrawn: @turns, unturned: @unturned }
      end

      # Is the world the state that was made anew before (+before+, whose key is
      # +key+)? Where seconds were let pass between the steps, another way there
      # has let other seconds pass: then it is that state if it is but for its times.
      def back_at?(before, key)
        snapshot = @database.snapshot
        mine = state_key(snapshot) # (this also takes stock of the times, see Runtime#state_key)
        return mine == key unless seconds_apart?

        @runtime.same_but_for_times?(snapshot, before.snapshot, before.scene, [{}, {}])
      end

      # How often setup, or a step, is taken with bytes drawn anew before its
      # values are left standing in whatever order they came (see in_reverse).
      TURNS = 120

      # Random values differ from one run to the next in more than what they are:
      # which of two is the greater differs too, and with it everything that goes
      # by their order - the first of the records whose ids are drawn at random,
      # the order find_each takes them in, a list sorted by token. Bytes that are
      # simply drawn anew put two values in the search's order every other time,
      # and code that goes by the order would then pass every other time.
      #
      # So what is run here - setup, or a step: the block, which is given the
      # pairs to go by (+tried+) and a list to put the values in that it finds in
      # the rows (+cells+, see Runtime#apart_from_tokens) - is run again, with
      # other bytes, until the values that stand together in one column of the
      # state it leads to stand in the opposite order to the search's, each pair
      # of them. A new value falls into the right place among those that are there
      # about one time in as many as there are, plus one. After TURNS times it is
      # left as it came out (a step that makes many such values at once does
      # that). Values that stood in the world before this was run stay what they
      # are however often it is run: if two of those have come to stand together
      # in the search's order (one was moved in beside the other), it is run once.
      #
      # Two values that were left in the search's order are owed (@owed): the
      # world is gone through again after this, with other values in every place,
      # and there the same is done for those two alone - what comes out there is
      # otherwise left as it comes. In the end the report says how many are still
      # owed: two values that have never been seen in the other order.
      #
      # It is run again as well - up to EDGES times in a row - where too few
      # bytes of a value differ for it to be unlike every other, and enough of
      # them could (see Tokens.values): other bytes tell which it is, for a byte
      # counts that differed in any of those runs. A token that is just long
      # enough has a letter alike in two runs every other time; a short code in
      # the middle of a word, or with the day between its halves, has the same
      # ones alike every time.
      #
      # Returns what the block returned the last time, and leaves the values it
      # found then in @cells.
      def in_reverse(pairs)
        turn = edges = 0
        seen = {}
        loop do
          tried = [pairs[0].merge(seen), pairs[1].dup]
          cells = []
          @edges_left = edges < EDGES
          result = catch(:other_bytes) { yield(tried, cells) }
          # (What the search's values were this time is kept, whether or not
          # this time is left standing.)
          seen.merge!(Tokens.seen(tried))
          if result.equal?(:other_bytes)
            edges += 1
            next
          end
          edges = 0
          wrong = unturned(cells)
          before = cells.select { |column, theirs, _| @placed.key?([column, theirs.b]) }
          if wrong.any? && unturned(before).empty? && turn < TURNS - 1
            turn += 1
            next
          end

          pairs[0].replace(tried[0])
          pairs[1].replace(tried[1])
          cells.each { |column, theirs, _| @placed[[column, theirs.b]] = true if column }
          @cells = cells
          @turns += turn
          if @first
            wrong.each { |pair| @owed[pair] = true }
            @unturned += 1 if wrong.any?
          else
            neighbours(cells).each { |pair, turned| @owed.delete(pair) if turned }
          end
          return result
        end
      ensure
        @edges_left = false
      end

      # How often in a row setup, or a step, is taken with other bytes because too
      # few bytes of a value differed (see in_reverse). A digit is the same in two
      # runs one time in ten: that it is in twelve more is once in a million
      # million.
      EDGES = 12

      # (inside in_reverse) Is +trouble+ - what Tokens.unlike found - one that
      # other bytes may clear: two values of which too few bytes differ, and
      # enough could? Then this is run again with other bytes, while it may.
      def other_bytes?(trouble)
        throw :other_bytes, :other_bytes if trouble && Tokens::OTHER_BYTES.include?(trouble.first) && @edges_left
      end

      # Those of +cells+ that should stand the other way round and do not: the
      # first time through the world, every two that are neighbours (see there);
      # after that, the ones that are owed. [[column, one, the other], ...].
      def unturned(cells)
        wrong = neighbours(cells).reject(&:last).map(&:first)
        @first ? wrong : wrong.select { |pair| @owed.key?(pair) }
      end

      # The values of +cells+ ([[database, table, column], the search's value,
      # this time's, ...]) that stand in one column of the rows, next to each
      # other by the search's values: [[[column, one, the other], do the two stand
      # the other way round this time?], ...].
      def neighbours(cells)
        cells.select(&:first).group_by(&:first).flat_map do |place, column|
          values = column.map { |_, theirs, ours| [theirs.b, ours.b] }.uniq.sort
          values.each_cons(2).map { |(first, one), (second, other)| [[place, first, second], (one <=> other) == 1] }
        end
      end

      ANEW = "무작위로 만든 값(토큰, 솔트)을 새로 뽑아서 온 세계를 다시 실행했더니, "
      OPAQUE_BROKEN = "무작위로 만든 값 말고 다른 것이 달라졌습니다: 앱이 그 값의 내용(어떤 글자로 시작하는지, 크기 비교, 정렬 순서, 잘라 쓴 일부)에 " \
        "따라 다르게 동작합니다. opaque_tokens의 가정이 이 앱에서는 성립하지 않아서, 걸음마다 뽑힌 값 하나씩만 본 탐색으로는 모든 경우를 " \
        "봤다고 말할 수 없습니다."
      SHORT_TOKEN = "실행마다 달라지는 글자가 너무 적습니다(달라지는 글자만 셉니다: 값의 앞뒤나 가운데에 늘 같은 글자 - 날짜, 낱말 - 가 " \
        "있어도 그것은 세지 않습니다. 숫자로만 된 값은 15자리, 16진수는 12자리, 소문자나 대문자 한 가지와 숫자로 된 값은 10자리, " \
        "대소문자가 섞인 값은 8자리부터 받습니다). " \
        "짧은 무작위 값(인증 코드, 토큰의 앞 몇 글자)은 실제 앱에서 서로 겹칠 수 있어서 '매번 새롭고 다른 어떤 값과도 다른 값'으로 칠 수 " \
        "없고, 겹쳤을 때 일어나는 일은 이 탐색이 보지 않았습니다."
      PAIRED_TOKEN = "탐색 때 한 값이던 것이 이번에는 서로 다른 두 값이거나, 그 반대입니다. 같은 값이 어디에 적히는지가 값의 내용에 따라 " \
        "달라졌다는 뜻이어서, opaque_tokens의 가정이 이 앱에서는 성립하지 않습니다."
      PLAIN_TEXT = "달라진 글이 무작위로 만든 값의 꼴이 아닙니다(그런 값은 숫자와 영문자, + / = _ . $ - 로 적힌 것만 알아봅니다). 앱이 무작위 값의 " \
        "내용에 따라 다른 글을 적었거나, 이런 꼴이 아닌 글자로 적은 무작위 값입니다. 어느 쪽인지 Proven이 가릴 수 없어서 opaque_tokens의 " \
        "가정을 확인하지 못했고, 걸음마다 뽑힌 값 하나씩만 본 탐색으로는 모든 경우를 봤다고 말할 수 없습니다."
      CHOSEN_BY_CONTENT = "걸음의 인자를 고르는 모델·스코프·블록이, 또는 그것이 읽는 앱의 코드가, 무작위로 만든 값의 내용에 따라 다른 것을 " \
        "고릅니다(흔한 것은 크기 순서입니다: id가 무작위인 모델의 first·last, order(:token)). opaque_tokens의 가정이 성립하지 않아서, " \
        "걸음마다 뽑힌 값 하나씩만 본 탐색으로는 모든 경우를 봤다고 말할 수 없습니다. 내용에 기대지 않는 것으로 고르면 됩니다(모델 전체, " \
        "where 조건, order(:created_at))."
      private_constant :ANEW, :OPAQUE_BROKEN, :SHORT_TOKEN, :PAIRED_TOKEN, :PLAIN_TEXT, :CHOSEN_BY_CONTENT

      def token_problem(text, path)
        if @stamping then problem(seconds_apart? ? :stamps : :stamps_near, stamps_text(text), path)
        else problem(:tokens, "#{ANEW}#{text}", path)
        end
        false
      end

      # The world as it stands - [the state, its key] - if it is the state of the
      # search with the rows +rows+, the scene +scene+ and the key +key+ but for
      # the values made of random bytes. If not, the block is told what differs.
      def arrived_anew(rows, scene, key, pairs, cells = nil)
        snapshot = @database.snapshot
        mine = state_key(snapshot)
        trouble =
          # (Where seconds were let pass on the way - see audit_stamps - the times
          # are other ones, and are left out of it.)
          if seconds_apart? then @runtime.apart_from_tokens(snapshot, rows, scene, pairs, cells, timeless: true)
          elsif mine == key then nil
          elsif mine.first != key.first then [:clock]
          else @runtime.apart_from_tokens(snapshot, rows, scene, pairs, cells)
          end
        other_bytes?(trouble)
        yield "탐색 때와 달랐습니다. #{token_trouble(trouble, snapshot)}" if trouble
        [Outside.new(snapshot, @clock.reading, @runtime.scene, nil), mine]
      end

      # How the step of +transition+ ended otherwise this time than in the search,
      # in words - leaving aside values made of random bytes in what it said and
      # in where its requests were sent on to. nil if it ended the same way.
      def ended_otherwise(transition, outcome, pairs)
        first = transition.outcome
        told = lambda do |one|
          [one.kind, one.error, one.assertions, one.seeds, one.held&.map { |answer| answer.first(2) }, one.seen&.map(&:first)]
        end
        said = lambda do |one|
          message = seconds_apart? ? Timeline.timeless(one.message) : one.message&.gsub(/(\d\d:\d\d:\d\d)\.\d+/, "\\1")
          [message, one.seen&.map { |_, location| location }]
        end
        if told.call(first) == told.call(outcome)
          trouble = Tokens.unlike(said.call(first), said.call(outcome), pairs) or return nil
          other_bytes?(trouble)
          return " 걸음이 남긴 말(단언의 메시지, 요청이 보내진 곳)이 달랐습니다. #{token_trouble([trouble[0], nil, *trouble.drop(1)])}"
        end

        whole = [first.kind, first.error, first.message] == [outcome.kind, outcome.error, outcome.message]
        "#{whole ? unlike(transition, outcome).split(" 달랐던 곳:").first : " 탐색 때는 '#{ending(first)}', 이번에는 '#{ending(outcome)}'."} #{OPAQUE_BROKEN}"
      end

      # The step of +transition+ came out otherwise with bytes drawn anew. Does it
      # with the bytes it was given in the search as well? Then that is the
      # problem, and it is noted as that.
      def not_the_bytes?(node, transition)
        @runtime.fresh_tokens = false
        keep_stamping(false) if @stamping
        go(node)
        outcome = again(transition, sights_at(node))
        return false if outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key

        unrepeatable(node, transition, outcome)
        true
      ensure
        @runtime.fresh_tokens = true
        keep_stamping(true) if @stamping
      end

      # (in words) What Tokens.unlike or Runtime#apart_from_tokens found:
      # [why, which part of the state, where in it, the search's value, this time's].
      # +snapshot+: the rows the place is in, where it is in the rows.
      def token_trouble(trouble, snapshot = nil)
        why, part, where, theirs, ours = trouble
        brief = lambda do |value|
          text = value.inspect
          text.size > 44 ? "#{text[0, 41]}..." : text
        end
        place = @runtime.token_place(part, where, snapshot)
        values = theirs.nil? && ours.nil? ? "" : "(탐색 때 #{brief.call(theirs)} / 이번 #{brief.call(ours)})"
        told = place.empty? && values.empty? ? "" : "달랐던 곳: #{place}#{values}. "
        case why
        when :clock then "시계가 선 초가 달랐습니다. #{OPAQUE_BROKEN}"
        when :order then "같은 초 안에 있는 시각들의 앞뒤 순서가 달랐습니다. #{OPAQUE_BROKEN}"
        when :short, :edge, :narrow then "#{told}#{SHORT_TOKEN}"
        when :paired then "#{told}#{PAIRED_TOKEN}"
        when :plain then "#{told}#{PLAIN_TEXT}"
        else "#{told}#{OPAQUE_BROKEN}"
        end
      end

      # ---- ids that carry the time they were made at ------------------------------

      # The search told every id that carries the time it was made at (uuid_v7)
      # the second the world was in and nothing below it, and so did every
      # re-check above (see Clock#stamp). To the app, all ids of one second were
      # made at its very start: each is earlier than every time read in that
      # second, and their order is the order of their random parts. In real
      # life that is so for ids made within one millisecond. An id made in a
      # later step comes after the ones made before, and the time it carries is
      # later than a time read before it.
      #
      # Whether the app makes anything of that is tried here: the whole world is
      # gone through again as world_anew goes through it - with random bytes
      # drawn anew, and every such id told the time the clock shows, a
      # millisecond or so after the step before.
      #
      # It is gone through four times, for an app may tell these from each other
      # and from the search's:
      #
      # - What is made and read within one step lies within one millisecond (the
      #   clock moves on a microsecond at each reading, as in the search), or
      #   each a millisecond after the one before (the slow pace). Both happen in
      #   real life: the first where a step does little between two readings,
      #   the second where it writes to the database in between. In the first,
      #   an id is earlier than a time read just before it, in the second it is
      #   later.
      # - Two steps follow each other within one second, or a whole second passes
      #   before every step, as in audit_seconds ("was there another message
      #   before this one, less than a second before?" is no in the search,
      #   where both carry the same time, and no where a second lies between
      #   them). The second is left out where the world has a step that lets a
      #   second pass whenever one likes (see waits_at_will): what seconds
      #   between its steps do, the search of such a world has seen for itself,
      #   with ids that say which second they were made in.
      #
      # The ids are other ones than in the search, and each stands for one of the
      # search's by its random part, like any value made of random bytes: that is
      # why this is done for a proof that says opaque_tokens, and no world that
      # makes such ids in its steps is searched to the end without. Everything
      # else must come out as in the search - every other value, every check,
      # the way every step ends, the steps there are to take - but for the times,
      # where seconds were let pass.
      #
      # These are four more ways of living through the world, and not all there
      # are: what the app does when, within one step, some of what it makes and
      # reads lies a millisecond apart and the rest does not is not gone through.
      def audit_stamps
        return unless @definition.tokens && @stamped_ids

        pace = slow_pace(@clock_peak, @nodes.map(&:depth).max.to_i + 1)
        unless pace
          problem(:stamps, "#{STAMPED} 그런 id에 실제로 담길 시각(만든 때의 밀리초)을 담아서 다시 실행해 보려 했지만, 한 길에서 시계를 읽는 횟수가 " \
                           "너무 많아 시각들을 띄울 자리가 없었습니다. #{STAMPS_UNSEEN}")
          return @audited = false
        end
        passed = []
        ways = [[:near, [1, pace[1]]], [:near, pace]]
        ways += [[:apart, [1, pace[1]]], [:apart, pace]] unless @waits
        ways.each do |mode, way|
          counted, found = in_child("재확인") do
            before = @problems.size
            counted = nil
            guarded do
              go(@nodes.first)
              load_like_the_search
              @stamping = [mode, way].freeze
              keep_stamping(true)
              Timeline.around = @instant.to_i if mode == :apart
              @runtime.fresh_tokens = true
              @sighted = {}
              @owed = {}
              @images = {}
              counted = world_anew(@budget[:seconds] * 2, [{}, {}], false)
            end
            note_unseen
            [counted, @problems.drop(before)]
          end
          found.each { |problem| problem(problem.kind, problem.message, problem.path) }
          return @audited = false unless counted && found.empty?

          passed << { states: counted[:states], runs: counted[:runs], stride: way[0], gap: way[1], wait: mode == :apart ? 1 : 0 }.freeze
        end
        @stamped = passed.freeze
      end

      # From here on this process tells such ids the time its clock shows, keeps
      # the slow pace and lets the seconds pass that audit_stamps has it let pass
      # (+on+) - or does none of it, as the search did.
      def keep_stamping(on)
        mode, (stride, gap) = @stamping
        on ? keep_pace([stride, 0], gap) : keep_pace(USUAL_PACE)
        @clock.moving = on
        @runtime.wait = on && mode == :apart ? 1 : 0
      end

      # Is this the pass of audit_stamps that lets a second pass before every step?
      def seconds_apart?
        @stamping&.first == :apart
      end

      STAMPED = "이 세계에서는 시각을 앞에 담는 id(uuid_v7)가 만들어집니다. 탐색은 그런 id에 그 세계의 초까지만 담았습니다: 같은 밀리초에 만든 " \
        "id들처럼, id에 담긴 시각은 그 초에 읽은 어느 시각보다도 이르고, id들의 순서는 무작위 부분이 정합니다."
      STAMPS_UNSEEN = "실제 앱에서는 걸음과 걸음 사이에 시간이 흐르므로 나중 걸음에서 만든 id가 더 뒤에 오고, id에 담긴 시각은 그 전에 읽은 " \
        "시각보다 나중입니다. 앱이 id의 순서나 id에 담긴 시각에 기대는지를 확인하지 못했으므로, 탐색이 본 것만으로는 모든 경우를 봤다고 말할 수 없습니다."
      STAMPS_MATTER = "실제 앱에서는 걸음과 걸음 사이에 시간이 흐르므로 나중 걸음에서 만든 id가 더 뒤에 오고, id에 담긴 시각은 그 전에 읽은 " \
        "시각보다 나중입니다. 그렇게 실행했을 때 달라졌다는 것은 앱이 id의 순서나 id에 담긴 시각에 따라 다르게 동작한다는 뜻입니다" \
        "(order(:id), id가 그런 모델의 first·last, id에서 읽어 낸 시각, id의 앞 글자들. 걸음 사이의 시간만으로, 또는 새로 뽑은 값만으로 " \
        "달라지는 것은 앞의 재확인들에서 나오지 않았습니다). 탐색이 본 것은 그 가운데 한 가지 경우뿐이어서, 모든 경우를 봤다고 " \
        "말할 수 없습니다. 순서나 시각이 필요한 곳에서 id 대신 따로 적어 둔 시각(created_at)이나 순번을 쓰면 확인할 수 있습니다."
      private_constant :STAMPED, :STAMPS_UNSEEN, :STAMPS_MATTER

      # (in words) What the pass of audit_stamps found: +text+ as world_anew
      # tells it, which goes on to say what it means where random bytes alone
      # were drawn anew. Here it means something else.
      def stamps_text(text)
        mode, (stride, gap) = @stamping
        told = [OPAQUE_BROKEN, SHORT_TOKEN, PAIRED_TOKEN, PLAIN_TEXT, CHOSEN_BY_CONTENT].reduce(text) { |left, said| left.sub(said, "") }.strip
        how = "걸음마다 그 앞에 #{mode == :apart ? "1초와 " : ""}#{with_commas(gap)}마이크로초를 두고 시계가 한 번 읽을 때마다 " \
          "#{with_commas(stride)}마이크로초씩 흐르게 해서"
        "#{STAMPED} 그런 id에 실제로 담길 시각(만든 때의 밀리초)을 담고 #{how}, 무작위로 만든 값을 새로 뽑아 온 세계를 다시 실행했더니, " \
          "#{told} #{STAMPS_MATTER}"
      end

      # ---- what a process had loaded -------------------------------------------

      # In the test environment an app loads a class when it is first used. The
      # search ran every step in one process, which by then had loaded whatever the
      # steps before it had used; an app that has just been started has loaded only
      # what its own steps used. Where the app asks what is loaded - subclasses,
      # descendants, a list that a class adds itself to when it is loaded - that
      # makes a difference: a rule nobody has mentioned yet is no rule.
      #
      # So every step is taken once more in a process that has loaded nothing
      # ahead: one process for each step (an action with one choice of arguments, a
      # job), which runs setup and then takes that step from every state the search
      # took it from. Nothing is loaded for it first, and nothing of the proof looks
      # at the world before the step (see unwatched): what such a process has
      # loaded, the app loaded by itself.
      #
      # A step that ends differently there is not a problem yet: a process that is
      # put into a state may still have loaded less than any process that got there
      # by itself. That step is then taken where it belongs - at the end of a real
      # execution, by one more process that walks to the state from an empty
      # database and takes nothing else there. If it ends differently there, the
      # search saw something that an app which has just been started does not do.
      #
      # Where the search loaded nothing after setup, every process that has run
      # setup has loaded the same, and none of this is needed. Nor is a step taken
      # again once the process has itself loaded all that the search had loaded
      # when it took that step: it would be taken with no less loaded than then.
      def audit_loads
        return if @loaded.size <= @setup_loads

        deadline = @budget[:seconds] * 2
        suspects = []
        load_groups.each do |indexes|
          return @audited = false if audit_out_of_time?(deadline)

          odd, found, taken = in_child("재확인") { take_unloaded(indexes) }
          return load_trouble(found) if found.any?

          suspects.concat(odd)
          @unloaded += taken
          @unloaded_groups += 1
        end
        suspects.sort.each do |index|
          return @audited = false if audit_out_of_time?(deadline)

          differs, found = in_child("재확인") { take_for_real(@transitions[index]) }
          return load_trouble(found) if found.any?

          if differs
            problem(:unrepeatable, "새 프로세스에서 빈 데이터베이스로 그 상태까지 걸어가 이 걸음을 실행했더니, #{differs.first} #{LOADED}", differs.last)
            return @audited = false
          end
          @load_walks += 1
        end
      end

      # No more processes than this are started to take the steps one by one. In a
      # world with more steps than that, steps of the same action share a process.
      LOAD_GROUPS = 64

      LOADED = "탐색은 한 프로세스에서 이 세계의 걸음을 모두 실행했으므로, 이 걸음을 실행할 때는 앞선 걸음들이 쓴 클래스가 이미 로드되어 있었습니다. " \
        "이 프로세스는 이 길에 쓰이는 것만 로드했습니다. test 환경은 클래스를 처음 쓸 때 로드하므로(config.eager_load = false), 앱이 " \
        "'지금 로드되어 있는 클래스'(subclasses, descendants, 클래스가 로드될 때 스스로 등록하는 목록)나 프로세스 안에 남는 상태에 기대면 " \
        "앞서 무엇을 실행했느냐에 따라 다르게 동작합니다. 목록을 읽기 전에 필요한 클래스를 로드하도록 고치거나(예: " \
        "Rails.autoloaders.main.eager_load_dir(\"app/models/rules\")), 모든 클래스를 미리 로드하는 설정(config.eager_load = true)으로 실행하면 그 차이가 없어집니다."

      def load_trouble(found)
        found.each { |problem| problem(problem.kind, problem.message, problem.path) }
        @audited = false
      end

      # Which transitions (by their place in @transitions) each process takes.
      def load_groups
        by_step = @transitions.each_index.group_by { |index| @transitions[index].step.key }
        return by_step.values if by_step.size <= LOAD_GROUPS

        by_label = by_step.values.group_by { |indexes| @transitions[indexes.first].step.label }
        share = [LOAD_GROUPS / by_label.size, 1].max
        by_label.values.flat_map { |steps| steps.each_slice((steps.size.to_f / share).ceil).map(&:flatten) }
      end

      # Returns the transitions that did not end as in the search, the problems
      # noted on the way, and how many steps were taken.
      def take_unloaded(indexes)
        before = @problems.size
        odd = []
        taken = 0
        guarded do
          mine = loading
          @runtime.start(@instant)
          have = {}
          counted = 0
          indexes.sort_by { |index| -index }.each do |index|
            transition = @transitions[index]
            node = @nodes[transition.from]
            mine.drop(counted).each { |name| have[name] = true }
            counted = mine.size
            # Has this process less loaded than the search had when it took the step?
            next if @loaded.first(@load_marks[index]).all? { |name| have[name] }

            go(node)
            taken += 1
            odd << index unless as_it_was?(unwatched(transition), transition)
          end
        end
        note_unseen
        [odd, @problems.drop(before), taken]
      end

      # Takes the step of +transition+ with nobody looking first: the step
      # properties are not asked. What they read before a step they read by
      # running a block of the proof, and a block that names a class has it loaded -
      # the very thing these processes are there to do without.
      def unwatched(transition)
        @runtime.perform(transition.step, fresh_job_id: true, weigh: false)
      end

      # Did the step end as in the search and lead where it led there? (What the
      # step properties said is left out: here they were not asked.)
      def as_it_was?(outcome, transition)
        outcome.doing == transition.outcome.doing && state_key(@database.snapshot) == transition.key
      end

      # Returns what was different in the real execution that ends with
      # +transition+ ([text, path], or nil), and the problems noted on the way.
      def take_for_real(transition)
        before = @problems.size
        differs = nil
        guarded { differs = walk_to(transition) }
        note_unseen
        [differs, @problems.drop(before)]
      end

      def walk_to(transition)
        node = @nodes[transition.from]
        path = path_to(node)
        passed = [node]
        passed.unshift(@nodes[passed.first.parent]) while passed.first.parent
        @runtime.start(@instant)
        return ["시작 상태가 탐색 때와 달랐습니다.", []] unless state_key(@database.snapshot) == passed.first.key

        path.each_with_index do |step, position|
          next if @runtime.perform(step, weigh: false).completed? && state_key(@database.snapshot) == passed[position + 1].key

          return ["걸음 #{step}이(가) 탐색 때와 다르게 끝났습니다.", path.first(position + 1)]
        end
        outcome = unwatched(transition)
        return nil if as_it_was?(outcome, transition)

        ["걸음 #{transition.step}의 결과가 탐색 때와 달랐습니다.#{unlike(transition, outcome)}", path + [transition.step]]
      end

      # The clock of such a process keeps another pace than the search's (see
      # keep_pace). States were told apart by which second a time lies in and by
      # which of two times is the earlier (see Timeline); an app that makes something
      # of the distance between two readings, or of the digits below the second,
      # ends a step differently now. If it does, the visit is made once more at the
      # usual pace, to tell that from state kept in the process.
      def fresh_start(node, transitions, pace, gap)
        before = @problems.size
        runs = 0
        guarded do
          go(node)
          load_like_the_search
          keep_pace(pace, gap)
          runs = visit_afresh(node, transitions)
          if @problems.size > before
            found = @problems.slice!(before..)
            text = pace_text
            keep_pace(USUAL_PACE)
            visit_afresh(node, transitions)
            if @problems.size == before
              # Not at the usual pace, then. But one run each way cannot tell the pace
              # from chance (or from something that happens only the first time): it
              # is the pace's doing only if it shows again at this pace.
              keep_pace(pace, gap)
              visit_afresh(node, transitions)
              what = found.first.message.delete_prefix(FRESH).split(KEPT_IN_PROCESS).first.to_s.strip
              if @problems.size > before
                @problems.slice!(before..)
                problem(:pace, "#{text} 다시 실행했더니 결과가 달라졌습니다. #{what} #{DISTANCE}", found.first.path)
              else
                problem(:unrepeatable,
                  "#{FRESH}#{what} 그런데 그 프로세스에서 두 번 더 실행했을 때는(보통 박자로 한 번, 같은 박자로 한 번) 탐색 때와 같았습니다. #{ONCE}",
                  found.first.path)
              end
            end
          end
        end
        note_unseen
        [@problems.drop(before), runs]
      end

      # The slow pace for a run that read the clock +reach+ times at the usual pace
      # and takes +steps+ steps: [stride, gap]. Before every step the clock is moved
      # on by the gap - SLOW, or as much as leaves half of REACH to the readings -
      # and at every reading by the stride: SLOW again if that fits into what is
      # left, and less in a world that reads the clock thousands of times on one
      # path. (Above 3 the stride is never a multiple of 2 or of 5: at a pace of
      # 1,000 every reading would fall on a whole millisecond, which is as special
      # as it is rare.) nil if not even the smallest pace fits into a second.
      def slow_pace(reach, steps)
        gap = [SLOW, room / 2 / (steps + 1)].min
        stride = [SLOW, (room - gap * (steps + 1)) / (reach + 1)].min
        stride -= 1 while stride > 3 && (stride.even? || (stride % 5).zero?)
        stride = 2 if stride < 2
        stride * (reach + 1) + gap * (steps + 1) <= Clock::LIMIT ? [stride, gap] : nil
      end

      # How far into a second the clock may get at the slow pace (see ROOM).
      def room
        return ROOM unless @least_written
        return REACH if @least_written <= REACH

        [@least_written - 1, ROOM].min
      end

      # ---- the same states, their times further apart --------------------------

      # A state stands for every state that holds the same times in the same order,
      # and the search kept the one it met first: its times lie a few microseconds
      # apart. To see whether the others would do the same, states spread over the
      # world (all of them, in a small one) are walked to again from an empty
      # database by a clock that keeps the slow pace - the same times in the same
      # order, far apart. There every check must answer, and every step must end,
      # as it did in the search, and lead where it led.
      #
      # Each walk is made by a process that has done nothing else and has loaded
      # nothing ahead: it is one real execution of the app, from its very start. So
      # it also tells whether the app does the same when it has loaded only what
      # this one path uses - the search had by then loaded what all the paths
      # before it used (see load_like_the_search for the processes that cannot do
      # without).
      def audit_paces
        pace = slow_pace(@clock_peak, @nodes.map(&:depth).max.to_i + 1) or return
        outgoing = @transitions.group_by(&:from)
        spread(@nodes, sample_size).each_with_index do |node, turn|
          if audit_out_of_time?(@budget[:seconds] * 2)
            @audited = false
            break
          end

          transitions = outgoing[node.id] || []
          ahead = turn.even? ? 1 : 0
          differs, found, runs, renamed = in_child("재확인") { walk_afresh(node, transitions, [pace[0], ahead], pace[1]) }
          if differs && found.empty?
            # At the usual pace too, in one more process? Then it is not the pace.
            usual, found, = in_child("재확인") { walk_afresh(node, transitions, USUAL_PACE, 0) }
            again = differs
            if found.empty? && usual.nil?
              # Nor is it if it does not show again at the slow pace: one run each way
              # cannot tell the pace from chance.
              again, found, = in_child("재확인") { walk_afresh(node, transitions, [pace[0], ahead], pace[1]) }
            end
            found = [walked_differently(differs, usual, pace, ahead, again)] if found.empty?
          end
          if found.empty?
            @pace = pace
            @walked += 1
            @walked_runs += runs
            @stood_in = [@stood_in, renamed].max
          else
            found.each { |problem| problem(problem.kind, problem.message, problem.path) }
            @audited = false
            break
          end
        end
      end

      # ---- the same steps, late in a second ---------------------------------------

      # The search's clock starts on a whole second and has not got far into it by
      # the time a small world is done; the slow walks get further, but past the
      # half only in a large one. An app that rounds a time to the second
      # (Time.current.round) gets "now" before the half and "a second from now"
      # after it - half of the time, in real life. So the walks are made once
      # more with the clock started LATE into its second.
      #
      # (Not where somebody wrote a fraction of a second down by hand: the clock
      # would overtake it, and the two would stand in another order than in the
      # search for no reason of the app's. Nor where the readings of a path do not
      # fit into the rest of the second.)
      def audit_late_starts
        return if @least_written || @clock_peak + LATE > Clock::LIMIT

        how = "시계를 초의 뒷부분(#{late_text(LATE)}초 지난 때)에서 시작해서"
        @late, = walks_at_other_times(how, :phase, PHASE) { |node, transitions| walk_afresh(node, transitions, USUAL_PACE, 0, lead: LATE) }
      end

      PHASE = "앱이 초 아래 숫자 자체에 기대고 있습니다. 시각을 초 단위로 반올림하는 코드(Time.current.round)가 그렇습니다: 초의 앞쪽 절반에서는 " \
        "'지금'이 되고 뒤쪽 절반에서는 '1초 뒤'가 됩니다. 실제 앱은 초 안의 아무 때에나 실행되므로, 탐색이 본 것(초의 맨 앞)만으로는 증명됐다고 할 " \
        "수 없습니다. 반올림 대신 버림(change(usec: 0), floor)을 쓰면 초 안의 어느 때든 같은 결과가 됩니다."

      # ---- the same steps, seconds apart ------------------------------------------

      # In a world none of whose steps lets time pass, the search took every step
      # within one second: its clock moves on by a microsecond when it is read, and
      # by nothing else. A real step comes seconds after the one before, at the
      # least. Whether the app then does something else is tried for the smallest
      # such distance: the states are walked to once more from an empty database,
      # each by a process that has done nothing else, and before every step a whole
      # second passes. Everything but the times must come out as in the search -
      # every other value of every row, the jobs, the answer of every check, the
      # way every step ends.
      #
      # A second is enough to part what the search saw tied - two rows written
      # "at the same time" where times are kept by the second (a column without
      # fractions, Time.current.to_i), an updated_at that is "later than"
      # created_at - and to cross a threshold below a second. What the app does
      # after minutes or days is another matter, and for the proof to say: with a
      # step that travels.
      #
      # One more thing is done on the way, where the proof has not fixed the time at
      # which its world begins. An app that sorts its times into slots (a key made
      # of Time.current.to_i / 10, one counter for each minute) does one thing for
      # two steps in the same slot and another for two steps on either side of
      # where a slot ends, and a second between two steps seldom falls just there.
      # So each walk begins at such a time - a few seconds later than the search
      # did - that the steps taken from its state come right after a whole
      # minute has begun, and the step before them right before.
      def audit_seconds
        @waits, @strides = waits_at_will
        return if @waits

        @aligned = @definition.clock.nil?
        how = "걸음마다 그 앞에 1초를 두고#{@aligned ? "(마지막 걸음은 분이 바뀐 직후에 오게 맞춰서)" : ""}"
        @apart, @apart_runs = walks_at_other_times(how, :passing, method(:passing)) do |node, transitions|
          walk_afresh(node, transitions, USUAL_PACE, 0, wait: 1, shift: minute_shift(node.depth))
        end
      end

      # The steps of this world that only let one second pass and can be taken
      # whenever one likes (the names of their actions), or nil if there is none;
      # and, of all steps that only let time pass and can be taken whenever one
      # likes, how many seconds the shortest lets pass (nil without any).
      #
      # With a step of one second the proof itself says how seconds pass between
      # its other steps, and the search has taken it in every place: before them,
      # between them and after them. A second before each step shows nothing the
      # search has not seen - and what it would "find" is that time matters in a
      # world that is about just that.
      #
      # Such a step lets whole seconds pass and changes nothing else, in every
      # state - or in every state up to some time, and does nothing at all from
      # then on (a wait that stops by itself: travel 1.second if Time.current < ...).
      # A step that lets time pass and does something more, a step that can only
      # be taken now and then, an app that sleeps: none of them is such a step.
      # With those, the search has seen time pass only where it happened to.
      #
      # A step that lets a day pass is no such step either: what the app does a
      # second later - on the same day - the search has not seen.
      def waits_at_will
        outgoing = @transitions.group_by(&:from)
        steps = nil
        moved = Hash.new { |bases, step| bases[step] = [] }
        stood = Hash.new { |bases, step| bases[step] = [] }
        strides = Hash.new { |seconds, step| seconds[step] = [] }
        @nodes.each do |node|
          here = (outgoing[node.id] || []).select do |transition|
            transition.step.is_a?(Runtime::Step) && transition.outcome.kind == :ok && (transition.key == node.key || waited?(node, transition))
          end
          steps = steps ? steps & here.map(&:step) : here.map(&:step)
          return nil if steps.empty?

          here.each do |transition|
            stride = transition.key.first - node.key.first
            (stride.positive? ? moved : stood)[transition.step] << node.key.first
            strides[transition.step] << stride if stride.positive?
          end
        end
        steps = steps.select { |step| moved[step].any? && (stood[step].empty? || moved[step].max < stood[step].min) }
        return nil if steps.empty?

        seconds = steps.select { |step| strides[step].all?(1) }
        [(seconds.map { |step| step.action.to_s }.uniq if seconds.any?), steps.map { |step| strides[step].min }.min]
      end

      # Did the step +transition+, taken from +node+, let whole seconds pass and do nothing else?
      def waited?(node, transition)
        transition.key.first > node.key.first && transition.key.drop(1) == node.key.drop(1)
      end

      # Did the whole search happen within one second?
      def one_second?
        @nodes.all? { |node| node.clock.first == @nodes.first.clock.first }
      end

      # What the search did not see of time passing, in words (for a world without
      # a step that waits a second at will): the sentence up to the end of its
      # verb, and what is to be said beside it.
      def unseen_passing
        if one_second?
          ["이 세계에는 시간을 보내는 걸음이 없어서, 탐색은 모든 걸음을 같은 1초 안에 실행했", "(Proven의 시계는 읽을 때마다 1마이크로초씩만 흐릅니다)"]
        elsif @strides
          ["이 세계에서 아무 때나 밟을 수 있는 '시간만 보내는 걸음'은 한 번에 적어도 #{with_commas(@strides)}초를 보내서, 탐색은 걸음과 걸음 사이에 " \
            "시간이 전혀 흐르지 않은 실행과 그만큼 넘게 흐른 실행만 봤", "(걸음 사이에 1초가 지난 경우는 보지 않았습니다)"]
        else
          ["이 세계에는 아무 때나 밟을 수 있는 '시간만 보내는 걸음'이 없어서, 탐색은 걸음과 걸음 사이에 시간이 흐르지 않는 실행만 봤",
           "(시간은 걸음 안에서 travel이나 sleep으로 보낸 만큼만 흘렀고, Proven의 시계는 그 밖에는 읽을 때마다 1마이크로초씩만 흐릅니다)"]
        end
      end

      def timeless_search
        "#{unseen_passing.first}습니다#{unseen_passing.last}"
      end

      # How many seconds later than the search a walk with a second before each of
      # its steps begins, so that the step after its first +depth+ steps comes
      # right after a whole minute has begun.
      def minute_shift(depth)
        @aligned ? -(@instant.to_i + depth + 1) % 60 : 0
      end

      # Walks to states spread over the world (all of them, in a small one) at
      # other times than the search did: the block makes one such walk and returns
      # what walk_afresh returns. Each walk is made by a process of its own, which
      # has run nothing else. A walk that comes out differently is made again as
      # the search made it, and once more as the block makes it (see otherwise):
      # then +how+ says in words what was different about it, and the problem is
      # one of the kind +kind+, explained by +why+.
      #
      # Those processes all come from one that has loaded what the search had
      # loaded by its end and has run nothing. What is tried here is what the time
      # does to the app, not what loading does - that is for audit_loads and
      # audit_paces, whose processes load nothing ahead - and so none of them has
      # to load the app's classes once more.
      #
      # Returns how many walks agreed with the search and how many steps they took.
      def walks_at_other_times(how, kind, why)
        agreed, runs, found, late = in_child("재확인") do
          before = @problems.size
          agreed = runs = 0
          found = []
          late = false
          guarded do
            go(@nodes.first)
            load_like_the_search
          end
          outgoing = @transitions.group_by(&:from)
          spread(@nodes, sample_size).each do |node|
            break if @problems.size > before
            break late = true if audit_out_of_time?(@budget[:seconds] * 2)

            transitions = outgoing[node.id] || []
            differs, found, steps = in_child("재확인") { yield(node, transitions) }
            if differs && found.empty?
              usual, found, = in_child("재확인") { walk_afresh(node, transitions, USUAL_PACE, 0) }
              again = differs
              again, found, = in_child("재확인") { yield(node, transitions) } if found.empty? && usual.nil?
              found = [otherwise(differs, usual, again, how, kind, why)] if found.empty?
            end
            break if found.any?

            agreed += 1
            runs += steps
          end
          [agreed, runs, @problems.drop(before) + found, late]
        end
        found.each { |problem| problem(problem.kind, problem.message, problem.path) }
        @audited = false if late || found.any?
        [agreed, runs]
      end

      # A walk with a second before each of its steps shows that the app came out
      # otherwise. Why, it does not show - so nothing is said here about what the
      # app "has": the usual reasons are given as that, and the one that can be
      # read off the run (a job that was to run at a set time) is named when the
      # run has such a job. +path+: the steps of the walk that came out otherwise.
      def passing(path)
        scheduled = path.find { |step| step.is_a?(Runtime::JobStep) && step.job["scheduled_at"] }
        "#{timeless_search}. #{format(SCHEDULED, scheduled.job["job_class"]) if scheduled}#{PASSING}"
      end

      SCHEDULED = "이 실행에는 예약된 작업(%s)이 있습니다. 탐색은 걸음을 곧바로 이어 실행하므로 여러 걸음에서 정한 시각들(기한, 예약 시각)이 " \
        "같은 초 안에 모이고, 예약된 작업은 그 초의 시각들이 모두 지난 다음에 실행됩니다. 걸음 사이에 시간이 흐르면 그 시각들이 서로 떨어져서, " \
        "작업 하나가 제때 실행될 때 다른 기한은 아직 남아 있습니다. 둘 다 실제로 일어나는 일인데 탐색은 앞의 것만 봤고, 여기서 달라진 것이 " \
        "그 때문일 수 있습니다. "

      PASSING = "걸음 사이에 1초가 흐르면 이 앱이 왜 다르게 동작하는지는 이 재확인만으로는 알 수 없습니다. 흔한 까닭은 같은 초에 생긴 두 시각을 " \
        "'같다'고 보는 코드(초 단위로 적는 열, Time.current.to_i, updated_at > created_at), 1초보다 짧은 시간을 재는 코드, 시각을 구간으로 묶어 " \
        "쓰는 코드(10초마다 바뀌는 키, 분마다 새로 세는 횟수)입니다. 실제 앱에서는 걸음 사이에 시간이 흐르므로, 탐색이 본 경우만으로 " \
        "증명됐다고 할 수 없습니다. 시간이 " \
        "흐르는 걸음을 증명에 적으면 그 경우도 탐색합니다(예: action(:wait) { travel 1.second } - 세계가 끝없이 커지지 않도록 bound로 범위도 " \
        "정해 주세요. 구간이 바뀌는 때를 보려면 clock으로 시작 시각을 그 직전에 맞춥니다). 그 걸음은 세계를 여러 배로 키웁니다: 제한 시간 " \
        "안에 끝나지 않으면 다른 범위(기록의 수 같은 것)도 함께 줄여야 합니다."

      # What a walk made in another way than the search (+how+, in words) says:
      # +differs+ is what it found, +usual+ what a walk made as in the search
      # found, +again+ what one more walk made in that other way found. Only what
      # shows both times in the other way, and not as in the search, is put down to
      # that way (a problem of the kind +kind+, explained by +why+: a text, or
      # something that makes one of the steps of the walk).
      def otherwise(differs, usual, again, how, kind, why)
        why = why.call(differs.last) if why.respond_to?(:call)
        if usual
          Problem.new(:unrepeatable, "새 프로세스에서 빈 데이터베이스로 이 상태까지 다시 걸어왔더니, #{usual.first} #{WALKED}", usual.last)
        elsif again.nil?
          Problem.new(:unrepeatable,
            "새 프로세스에서 #{how} 빈 데이터베이스에서 이 상태까지 다시 걸어왔더니, #{differs.first} 그런데 새 프로세스 둘이 한 번씩 더 " \
            "걸었을 때는(탐색 때처럼 한 번, 같은 방식으로 한 번) 탐색 때와 같았습니다. #{ONCE}",
            differs.last)
        else
          Problem.new(kind, "#{how} 빈 데이터베이스에서 이 상태까지 다시 걸어왔더니, #{differs.first} #{why}", differs.last)
        end
      end

      WALKED = "탐색은 한 프로세스에서 이 세계의 걸음을 모두 실행했고, 이 프로세스는 이 길 하나만 걸었습니다. 프로세스 안에 남는 상태(메모이제이션, " \
        "클래스 변수, 전역 설정)나, 그때까지 어떤 클래스가 로드되어 있었는지(subclasses, descendants, 클래스가 로드될 때 등록되는 것)에 따라 " \
        "앱이 다르게 동작합니다."

      ONCE = "한 번만 다르게 끝났다는 것은 실행할 때마다 달라지는 코드(무작위로 뽑는 값, 실제 시각)나 프로세스 안에 남는 상태(메모이제이션, " \
        "클래스 변수)가 있다는 뜻이어서, 모든 경우를 다 봤다고 말할 수 없습니다."

      # +differs+: what the slow walk found; +usual+: what the walk at the usual pace
      # found; +again+: what one more slow walk found.
      def walked_differently(differs, usual, pace, ahead, again)
        slowly = "걸음마다 그 앞에 #{with_commas(pace[1])}마이크로초를 두고 시계가 한 번 읽을 때마다 #{with_commas(pace[0])}마이크로초씩 흐르게 해서" \
          "#{" (#{ahead}마이크로초 어긋나게)" if ahead.positive?}"
        otherwise(differs, usual, again, slowly, :pace, DISTANCE)
      end

      # Returns what the walk found to be different ([text, path], or nil), the
      # problems noted on the way, how many steps were taken, and how many digests
      # in the proof's variables stood in for other ones of the search (see walk).
      #
      # +wait+: whole seconds that pass before every step (see audit_seconds).
      # +lead+: how far into its second the clock starts (see audit_late_starts).
      # +shift+: how many seconds later than the search the walk begins.
      def walk_afresh(node, transitions, pace, gap, wait: 0, lead: nil, shift: 0)
        before = @problems.size
        differs = nil
        pairs = [{}, {}]
        guarded do
          keep_pace(pace, gap)
          @clock.lead = lead if lead
          @runtime.wait = wait
          @clock.origin = @instant.to_i + shift unless shift.zero?
          differs = walk(node, transitions, pairs, apart: wait.positive?, start: @instant + shift)
        end
        note_unseen
        [differs, @problems.drop(before), path_to(node).size + transitions.size, pairs[0].count { |theirs, ours| theirs != ours }]
      end

      # The step +step+ of the search, taken from the state +node+, as a walk with
      # seconds between its steps has it. A job is known by its data, its times
      # among them, and here the times are other ones: it is the job that stands
      # where the search's stood among the jobs that are the same but for their times.
      # (+listed+: the steps that can be taken from here, if the caller has them.)
      def step_here(step, node, timeless, listed = nil)
        return step unless step.is_a?(Runtime::JobStep)

        wanted = timeless.call(step)
        alike = ->(other) { other.is_a?(Runtime::JobStep) && timeless.call(other) == wanted }
        place = @steps[node.id].select(&alike).index { |other| other.key == step.key }
        here = (listed || @runtime.steps).select(&alike)[place.to_i] || step
        # (It is given the random bytes the search's step was given - see Tokens.)
        here.drawn ||= step.drawn unless here.equal?(step)
        here
      end

      # Walks to +node+ from an empty database and does there what the search did
      # there. Returns nil if all of it went as in the search, or what did not, and
      # where: [text, path].
      #
      # A state on the way is the search's state if it has the same key - or
      # differs from it only in digests the proof keeps in its variables (the ETag
      # a browser remembers), each of which stands in for one digest of the search
      # all along the walk (+pairs+, see Timeline.alike?). What the app does with
      # them still has to come out as it did: every step, every check.
      #
      # +apart+: the walk is made with whole seconds passing before every step
      # (see audit_seconds). Then no state on the way can be the search's state,
      # whose times all lie in one second. It counts as that state if it differs
      # from it in nothing but its times (Runtime#same_but_for_times?); and a job
      # the search ran is, here, the job that stands where it stood among the jobs
      # that are the same but for their times.
      #
      # +start+: when the walk begins. (A walk with seconds between its steps may
      # begin at another time than the search did: all it is compared in is what
      # is left when the times are taken out.)
      def walk(node, transitions, pairs, apart: false, start: @instant)
        Timeline.around = @instant.to_i if apart
        path = path_to(node)
        passed = [node]
        passed.unshift(@nodes[passed.first.parent]) while passed.first.parent
        # Is the world, whose rows are +snapshot+, in the state +expected+ of the search?
        there = lambda do |snapshot, expected|
          key = state_key(snapshot) # (this also takes stock of the times, see Runtime#state_key)
          if apart then expected.nil? || @runtime.same_but_for_times?(snapshot, expected.snapshot, expected.scene, pairs)
          else @runtime.same_state?(key, expected.key, expected.scene, pairs)
          end
        end
        timeless = lambda do |step|
          Values.exact(Timeline.timeless(step.is_a?(Runtime::JobStep) ? ["job", step.job] : [step.action.to_s, step.args.to_a]))
        end
        @runtime.start(start)
        path.each_with_index do |step, position|
          unless @runtime.perform(apart ? step_here(step, passed[position], timeless) : step, weigh: false).completed?
            return ["걸음 #{step}이(가) 탐색 때와 달리 끝까지 실행되지 않았습니다.", path.first(position + 1)]
          end

          expected = passed[position + 1]
          snapshot = @database.snapshot
          next if there.call(snapshot, expected)

          return ["걸음 #{step}이(가) 이른 상태가 탐색 때와 달랐습니다." \
                  "#{unlike_states(expected.snapshot, snapshot, expected.scene, @runtime.scene, timeless: apart)}", path.first(position + 1)]
        end
        snapshot = @database.snapshot
        unless there.call(snapshot, node)
          return ["시작 상태가 탐색 때와 달랐습니다." \
                  "#{unlike_states(node.snapshot, snapshot, node.scene, @runtime.scene, timeless: apart)}", path]
        end

        here = Outside.new(snapshot, @clock.reading, @runtime.scene, nil)
        if (changed = changed_answer(node, properties(:bound)))
          return ["확인 블록 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다.#{READS_THE_CLOCK if apart}", path]
        end

        go(here)
        listed = @runtime.steps
        unless apart ? listed.map(&timeless) == @steps[node.id].map(&timeless) : listed.map(&:key) == @steps[node.id].map(&:key)
          return ["거기서 할 수 있는 걸음의 목록이 탐색 때와 달랐습니다.", path]
        end

        @arrivals ||= @nodes.to_h { |known| [known.key, known] }
        transitions.each do |transition|
          go(here)
          led_to = @arrivals[transition.key] || @beyond[transition.key]
          if apart
            outcome = @runtime.perform(step_here(transition.step, node, timeless, listed), fresh_job_id: true,
              weigh: !transition.outcome.held.nil?)
            same = outcome.timeless == transition.outcome.timeless && there.call(@database.snapshot, led_to)
          else
            outcome = again(transition)
            same = outcome.signature == transition.outcome.signature &&
              @runtime.same_state?(state_key(@database.snapshot), transition.key, led_to&.scene, pairs)
          end
          unless same
            return ["걸음 #{transition.step}의 결과가 탐색 때와 달랐습니다.#{unlike(transition, outcome, timeless: apart)}", path + [transition.step]]
          end
          next unless outcome.completed? && (changed = changed_on_arrival(transition.key))

          return ["걸음 #{transition.step} 뒤에 확인 블록 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다.#{READS_THE_CLOCK if apart}",
                  path + [transition.step]]
        end
        nil
      end

      # (Said of a check whose answer changed in a state that is the search's state but for its times.)
      READS_THE_CLOCK = " 그 상태는 시각 말고는 탐색 때와 같았으므로, 이 블록이 - 또는 블록이 부르는 앱의 코드가 - 시계를 읽고 있고 걸음 사이에 흐른 " \
        "시간에 따라 다른 답을 낸 것입니다."

      # Returns how many steps were taken.
      def visit_afresh(node, transitions)
        go(node)
        if (changed = changed_answer(node, properties(:bound)))
          problem(changed.kind == :bound ? :unsteady_bound : :unrepeatable,
            "#{FRESH}확인 블록 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다. #{KEPT_IN_PROCESS}", path_to(node))
          return 0
        end

        go(node)
        unless @runtime.steps.map(&:key) == @steps[node.id].map(&:key)
          problem(:unrepeatable, "#{FRESH}행동의 인자로 고를 값의 목록이 탐색 때와 달랐습니다. #{KEPT_IN_PROCESS}", path_to(node))
          return 0
        end

        transitions.each_with_index do |transition, taken|
          go(node)
          outcome = again(transition)
          unless outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key
            problem(:unrepeatable,
              "#{FRESH}걸음 #{transition.step}의 결과가 탐색 때와 달랐습니다.#{unlike(transition, outcome)} #{KEPT_IN_PROCESS}",
              path_to(node) + [transition.step])
            return taken + 1
          end
          next unless outcome.completed? && (changed = changed_on_arrival(transition.key))

          problem(:unrepeatable,
            "#{FRESH}걸음 #{transition.step} 뒤에 확인 블록 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다. #{KEPT_IN_PROCESS}",
            path_to(node) + [transition.step])
          return taken + 1
        end
        transitions.size
      end

      # What came out differently this time, for the developer who has to find out why.
      # +left+: the world the step led to the first time, if that is not one of
      # the states the search kept.
      # (+timeless+: times are not what is being compared, see walk.)
      def unlike(transition, outcome, left = nil, timeless: false)
        first = transition.outcome
        unless (timeless ? outcome.timeless : outcome.signature).first(3) == (timeless ? first.timeless : first.signature).first(3)
          return " 탐색 때는 '#{ending(first)}', 이번에는 '#{ending(outcome)}'."
        end
        unless outcome.seen == first.seen
          return " 요청이 받은 응답이 달랐습니다: 탐색 때는 #{answers(first.seen)}, 이번에는 #{answers(outcome.seen)}."
        end
        unless outcome.seeds == first.seeds
          return " 앱이 생성기를 만들면서 준 씨앗이 달랐습니다: 탐색 때는 #{sown(first.seeds)}, 이번에는 #{sown(outcome.seeds)}. 같은 상태에서 " \
                 "같은 걸음을 실행했는데 씨앗이 다르다면, 그 씨앗은 상태에 없는 것(시계의 자릿수, 메모리 주소, 프로세스 번호)에서 나온 것이고 " \
                 "그 생성기가 내는 수는 무작위로 뽑은 수와 같습니다."
        end
        unless outcome.assertions == first.assertions
          return " 실행된 단언의 수가 달랐습니다: 탐색 때는 #{first.assertions}개, 이번에는 #{outcome.assertions}개."
        end
        if outcome.held && (told = outcome.held.zip(Array(first.held)).find { |now, then_| now&.first(2) != then_&.first(2) })
          number = (told.first || told.last).first
          return " 걸음 전후를 견준 답이 달랐습니다(#{@properties[number].description.inspect}): 탐색 때는 #{said(told.last)}, 이번에는 #{said(told.first)}."
        end

        left ||= (@arrivals ||= @nodes.to_h { |node| [node.key, node] })[transition.key] || @beyond[transition.key]
        unlike_states(left&.snapshot, @database.snapshot, left&.scene, @runtime.scene, timeless: timeless)
      end

      # What a step property said (see Runtime::Outcome#held), in a word.
      def said(answer)
        { true: "참", false: "거짓", error: "답 없음" }.fetch(answer&.[](1), "묻지 않음")
      end

      # (see Runtime::Outcome#seeds)
      def sown(seeds)
        return "(씨앗을 준 생성기 없음)" if seeds.nil? || seeds.empty?

        seeds.map { |seed, where| "#{seed}(#{relative(where)})" }.join(", ")
      end

      def answers(seen)
        return "(요청 없음)" if seen.nil? || seen.empty?

        seen.map { |status, location| location ? "#{status}(→ #{location})" : status.to_s }.join(", ")
      end

      # +wanted+ and +got+: the scenes that go with the two sets of rows.
      def unlike_states(expected, actual, wanted = nil, got = nil, timeless: false)
        return "" unless expected

        places = @database.difference(expected, actual, timeless: timeless)
        if wanted && got
          places += @runtime.scene_difference(wanted, got, timeless: timeless)
          places = [timeless ? "시각이 아닌 값" : "같은 초 안에 있는 시각들의 앞뒤 순서"] if places.empty?
        elsif places.empty?
          places = ["데이터베이스 밖(큐에서 기다리는 작업, 증명의 변수, 쿠키)이거나 같은 초 안에 있는 시각들의 앞뒤 순서"]
        end
        " 달랐던 곳: #{places.first(4).join(", ")}."
      end

      def ending(outcome)
        case outcome.kind
        when :ok then "끝까지 실행됨"
        when :failed then "단언 실패: #{outcome.message.to_s.lines.first.to_s.strip[0, 80]}"
        when :raised then "예외 #{outcome.error}"
        else "실행할 수 없음"
        end
      end

      # +count+ of +items+, evenly apart, the first and the last among them.
      def spread(items, count)
        return items if count >= items.size
        return items.last(count) if count < 2

        Array.new(count) { |position| items[position * (items.size - 1) / (count - 1)] }.uniq
      end

      def audit_steps(deadline)
        rounds = @transitions.empty? ? 0 : (MINIMUM_RECHECKS.to_f / @transitions.size).ceil
        rounds.times do |round|
          # Where a step arrives, the checks are asked in the world as this run left
          # it - its times are other times than the search's - once for every state.
          asked = {}
          (round.even? ? @transitions.reverse_each : @transitions.each).each do |transition|
            return false if audit_out_of_time?(deadline)

            node = @nodes[transition.from]
            go(node)
            outcome = again(transition, sights_at(node))
            key = state_key(@database.snapshot)
            unless outcome.signature == transition.outcome.signature && key == transition.key
              unrepeatable(node, transition, outcome)
              return false
            end

            @rechecked += 1
            next if !outcome.completed? || asked[key]

            asked[key] = true
            changed = changed_on_arrival(key) or next
            if only_the_pace_differs?(node, transition)
              problem(:pace,
                "#{pace_text} 같은 상태에서 같은 걸음을 다시 실행했더니, 걸음 #{transition.step} 뒤에 확인 블록 " \
                "#{changed.description.inspect}의 답이 탐색 때와 달랐습니다. #{DISTANCE}",
                path_to(node) + [transition.step])
            else
              problem(:unrepeatable,
                "같은 상태에서 같은 걸음을 다시 실행했더니, 걸음 #{transition.step} 뒤에 확인 블록 #{changed.description.inspect}의 답이 " \
                "탐색 때와 달랐습니다. 실행할 때마다 달라지는 코드(무작위 값, 실제 시각)나 DB 밖에 남는 상태(메모이제이션, 클래스 변수, 캐시)가 " \
                "있으면 모든 경우를 다 봤다고 말할 수 없습니다.",
                path_to(node) + [transition.step])
            end
            return false
          end
        end
        true
      end

      def audit_listings(deadline)
        @nodes.reverse_each do |node|
          return false if audit_out_of_time?(deadline)

          go(node)
          next if @runtime.steps.map(&:key) == @steps[node.id].map(&:key)

          problem(:unrepeatable, "같은 상태에서 행동의 인자를 다시 나열했더니 목록이 달랐습니다.", path_to(node))
          return false
        end
        true
      end

      def audit_answers(deadline)
        bounds = properties(:bound)
        states = @nodes + @outside
        each_round = @nodes.sum { |node| bounds.size + node.answers.size } + @outside.size
        rounds = each_round.zero? ? 0 : (MINIMUM_RECHECKS.to_f / each_round).ceil
        rounds.times do |round|
          (round.even? ? states.reverse_each : states.each).each do |state|
            return false if audit_out_of_time?(deadline)

            go(state)
            changed = changed_answer(state, bounds) or next
            problem(changed.kind == :bound ? :unsteady_bound : :unrepeatable,
              "같은 상태에서 같은 확인 블록을 다시 실행했더니 답이 달랐습니다: #{changed.description.inspect}. " \
              "실행할 때마다 답이 달라지는 확인으로는 아무것도 증명할 수 없습니다.",
              state.is_a?(Node) ? path_to(state) : nil)
            return false
          end
        end
        true
      end

      # The check that answers differently now, in the state the world is in.
      def changed_answer(state, bounds)
        if state.is_a?(Node)
          bounds.each do |bound, _|
            @rechecked_checks += 1
            return bound unless @runtime.check(bound).status == :true
          end
          state.answers.each do |number, status|
            @rechecked_checks += 1
            return @properties[number] unless @runtime.check(@properties[number]).status == status
          end
          return nil
        end

        bounds.each do |bound, number|
          @rechecked_checks += 1
          status = @runtime.check(bound).status
          next if status == :true

          return number == state.bound && status == :false ? nil : bound
        end
        @properties[state.bound]
      end

      def audit_out_of_time?(deadline)
        return false if elapsed < deadline

        problem(:unfinished, "모든 경우를 한 번씩 실행했지만, 시간 한도 안에 두 번째 실행(재확인)을 끝내지 못했습니다.")
        true
      end

      # What the run did that cannot be followed. Jobs that never reached Rails'
      # test adapter ran on the spot or went to a real queue. SQL that asked the
      # database for the time or for a random number got an answer Proven does not
      # control. A value written to a cache stays there, outside every state.
      def note_unseen
        @runtime.unexplorable_jobs.each_key do |how|
          problem(:jobs,
            case how
            when :performed
              "탐색하지 못한 작업(Active Job)이 있습니다. 큐에 들어간 작업이 블록 안에서 그 자리에서 실행됐습니다" \
              "(perform_enqueued_jobs, assert_performed_jobs, assert_performed_with, assert_emails 같은 도우미나 어댑터의 설정). " \
              "그러면 '그 작업이 나중에 실행되는 경우'가 세계에서 빠집니다. Proven이 기다리는 작업을 걸음으로 실행하니 그 도우미를 지워 주세요. " \
              "큐에 들어갔는지는 assert_enqueued_with / assert_enqueued_emails로 단언할 수 있습니다."
            when :removed
              "탐색하지 못한 작업(Active Job)이 있습니다. 블록이 큐에서 기다리던 작업을 지웠습니다(clear_enqueued_jobs 등). " \
              "지워진 작업이 나중에 하는 일은 세계에서 빠집니다."
            else
              "탐색하지 못한 작업(Active Job)이 있습니다. 작업을 받은 큐 어댑터: #{how}. Proven은 Rails의 test 큐 어댑터가 " \
              "받아 둔 작업만 '나중에 실행되는 걸음'으로 탐색합니다. 그 밖의 어댑터로 간 작업이 나중에 하는 일은 확인하지 못했습니다."
            end)
        end
        @runtime.unseen[:real_clock] ||= [@clock.wall, *(@clock.reached ? [:stamp, @clock.reached] : [])] if @clock.wall
        @runtime.unseen[:real_clock] ||= [@clock.steady, :steady] if @clock.steady && @clock.travelled?
        @runtime.unseen[:real_clock] ||= [@clock.program[0], @clock.program[2], @clock.program[1]] if @clock.program
        @runtime.unseen[:file_clock] ||= @clock.files if @clock.files
        @runtime.unseen[:nap] ||= @clock.nap if @clock.nap
        @runtime.unseen[:deadline] ||= @clock.race if @clock.race
        @runtime.unseen[:load_clock] ||= [@clock.stale] if @clock.stale
        @runtime.unseen.each do |kind, (what, *more)|
          shown = what.to_s.gsub(/\s+/, " ").strip[0, 160]
          problem(kind,
            case kind
            when :database_clock
              "앱이 데이터베이스에게 지금 시각을 물었습니다(#{shown}). 데이터베이스의 시계는 Proven이 멈춰 둔 시계를 따르지 않고, " \
              "travel로 움직이지도 않습니다. 시각에 따라 달라지는 일을 실제와 다르게 탐색했을 수 있습니다. " \
              "Ruby의 시각(Time.current)을 SQL에 넘기도록 적으면 확인할 수 있습니다." \
              "#{" insert_all·upsert_all은 created_at·updated_at을 데이터베이스의 시계로 채웁니다: 행마다 created_at: Time.current, updated_at: Time.current를 직접 넘기세요." if what.to_s.match?(/\A\s*INSERT\b.*\bVALUES\b.*'NOW'/im)}"
            when :real_clock
              if more.first == :steady
                "앱이 '시간이 얼마나 지났는지'를 운영체제의 시계로 쟀습니다(#{relative(shown)}: Process.clock_gettime(Process::CLOCK_MONOTONIC)). " \
                "그 시계는 Proven의 시계를 따르지 않습니다: travel로 보낸 시간도, sleep으로 쉰 시간도 거기서는 흐르지 않습니다. 이 세계에는 시간을 " \
                "보내는 걸음이 있어서 두 시계가 어긋났고, 지난 시간에 따라 달라지는 일을 실제와 다르게 탐색했을 수 있습니다. 이런 세계에서 나온 결과는 " \
                "증명으로도 반례로도 삼지 않습니다. Time.current끼리의 차이로 재면 확인할 수 있습니다."
              elsif more.first == :fork
                "앱이 프로세스를 갈랐습니다(fork — #{relative(shown)}). 갈라져 나온 프로세스가 하는 일은 - 다른 프로그램을 실행하든(exec), 앱의 " \
                "코드를 이어서 실행하든 - 이 걸음이 끝난 뒤를 포함해 언제든 일어날 수 있고, Proven은 그것을 따라가지 못합니다. 다른 프로그램을 " \
                "실행했다면 거기서 읽는 시각은 Proven의 시계가 아니라 운영체제의 시계입니다. 그래서 이런 세계에서 나온 결과는 증명으로도 반례로도 " \
                "삼지 않습니다. 나중에 할 일을 Active Job으로 큐에 넣으면(perform_later) '나중에 실행되는 걸음'으로 확인할 수 있습니다."
              elsif more.first == :program
                "앱이 다른 프로그램을 실행했습니다(#{more.last.to_s.empty? ? "" : "#{more.last} — "}#{relative(shown)}). 다른 프로그램은 Proven의 시계를 " \
                "보지 못합니다: 거기서 읽는 시각(date 같은 명령)은 운영체제의 시계이고 travel로 움직이지도 않습니다. 그 프로그램이 시각을 " \
                "읽는지, 무엇을 남기는지 Proven이 알 수 없어서, 이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. 시각이 필요한 " \
                "것이면 Time.current를 쓰면 확인할 수 있습니다."
              elsif more.first == :stamp
                kind, name, place = more.last
                who =
                  case kind
                  when :subscriber then "구독자 #{name}#{"(#{relative(place)})" if place}"
                  when :patched then "Rails의 로그 구독자 #{name}에 다른 코드가 얹은 메서드#{"(#{relative(place)})" if place}"
                  when :filter then "구독자를 등록할 때 준 블록#{"(#{relative(place)})" if place}"
                  else "앱이나 gem이 Rails.event.subscribe로 등록한 구독자, 또는 Rails의 로그 구독자에 얹은 메서드"
                  end
                "Rails의 이벤트 리포터(Rails.event)가 이벤트에 운영체제의 시각을 찍어 넘겼습니다(#{relative(shown)}: " \
                "Process.clock_gettime(Process::CLOCK_REALTIME)). 그 이벤트를 받는 것이 Rails에 딸린 로그 구독자뿐이면 그 시각은 로그 한 줄에만 " \
                "닿으므로 넘어가지만, 이 이벤트는 다른 코드도 받았습니다: #{who}. 그 코드가 받은 시각은 Proven의 시계를 따르지 않고 travel로 " \
                "움직이지도 않으며, 그 코드가 그 시각을 쓰는지를 Proven은 알 수 없습니다. 그래서 이런 세계에서 나온 결과는 증명으로도 반례로도 " \
                "삼지 않습니다. 테스트 환경에서 그 코드가 이벤트를 받지 않게 하면(예: unless Rails.env.test?) 확인할 수 있습니다."
              else
                "앱이 운영체제의 시계를 직접 읽었습니다(#{relative(shown)}: Process.clock_gettime(Process::CLOCK_REALTIME)). 그 시계는 Proven의 " \
                "시계를 따르지 않고(Rails의 travel_to도 그 시계는 움직이지 못합니다) travel로 움직이지도 않습니다. 시각에 따라 달라지는 일을 " \
                "실제와 다르게 탐색했을 수 있어서, 이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. Time.current(또는 Time.now)를 쓰면 확인할 수 있습니다."
              end
            when :file_clock
              "앱이 파일의 시각을 읽었습니다(#{relative(shown)}: #{more.first}). 파일의 시각은 운영체제의 시계로 찍히고, Proven의 시계를 따르지 " \
              "않습니다(travel로 움직이지도 않습니다). 그 시각을 Time.current와 견주는 코드를 실제와 다르게 탐색했을 수 있어서, 이런 세계에서 나온 " \
              "결과는 증명으로도 반례로도 삼지 않습니다. 시각을 데이터베이스에 적어 두고(예: touched_at: Time.current) 그것을 읽게 하면 확인할 수 있습니다."
            when :nap
              "걸음 안에서 초 단위로 떨어지지 않는 시간을 쉬었습니다(#{more[1] ? "제한 시간에 끊긴 sleep이 쉰 시간 #{more.first}초" : "sleep #{more.first}"} — " \
              "#{relative(shown)}). Proven에서 sleep은 기다리지 않고 " \
              "그만큼 시간이 흐른 것으로 칩니다(sleep 2는 travel 2.seconds와 같습니다). 그런데 초 아래의 길이는 Proven의 시계가 담지 못합니다: 같은 초 " \
              "안의 시각들은 앞뒤 순서로만 구별합니다. 쉰 만큼의 시간이 흐르지 않은 세계이므로, 여기서 나온 결과는 증명으로도 반례로도 삼지 않습니다. " \
              "초 단위로 쉬게 하거나(sleep 1), 증명에서 시간을 보내려는 것이면 travel을 쓰세요(travel 2.seconds). 스레드가 끝나기를 " \
              "기다리는 것이면 sleep으로 살피는 대신 join을 쓰세요."
            when :deadline
              limited = "Proven의 시계에서는 쉬는 시간(sleep)만 흐르고, 그 사이에 하는 일에는 시간이 걸리지 않는 것으로 칩니다. 제한 시간도 그 시계로 " \
                        "따집니다."
              case more.first
              when :real
                "제한 시간(Timeout.timeout — #{relative(shown)})이 실제로 흐른 시간 때문에 다 됐습니다: 블록 안에서 sleep이 아닌 것(계산, 다른 " \
                "스레드나 입출력을 기다리는 일)이 실제로 그만큼 걸렸습니다. #{limited} 실제로 걸린 시간은 기계마다, 실행마다 다르기 때문에, " \
                "이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다."
              when :nested
                "겹쳐 걸린 제한 시간(Timeout.timeout 안의 Timeout.timeout — #{relative(shown)}) 가운데 어느 것이 먼저 다 되는지가 Proven의 " \
                "시계와 실제 시계에서 달랐습니다. #{limited} 어느 것이 블록을 끊었는지 Proven이 정할 수 없어서, 이런 세계에서 나온 결과는 " \
                "증명으로도 반례로도 삼지 않습니다."
              when :lost
                "제한 시간(Timeout.timeout)이 다 됐는데 블록이 끊기지 않았습니다(#{relative(shown)}). 제한 시간을 Timeout의 타이머가 아닌 다른 " \
                "것이 지키고 있어서(Fiber 스케줄러 같은 것), 언제 끊기는지 Proven이 알 수 없습니다. 이런 세계에서 나온 결과는 증명으로도 " \
                "반례로도 삼지 않습니다."
              else
                "제한 시간(Timeout.timeout — #{relative(shown)})이 걸린 블록에서, 쉬는 시간이 아니라 일하는 데 실제로 걸린 시간이 제한 시간을 " \
                "거의 채웠습니다. #{limited} 이 블록이 제한 시간 안에 끝나는지는 그 가정 밖의 일(이 기계가 얼마나 빠른가)에 달려 있어서, " \
                "이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다."
              end
            when :load_clock
              "앱의 클래스가 로드되면서 시계를 읽었습니다(#{shown}). 그 클래스는 이 세계에서 시간이 흐른 뒤에 처음 쓰였기 때문에, 앱이 시작한 " \
              "때가 아니라 그때의 시각을 읽어 간직합니다. 실제 앱에서도 그 값은 클래스가 언제 로드되느냐(부팅할 때인지, 처음 쓰일 때인지)에 달려 " \
              "있고, 한번 정해지면 시간이 흘러도 그대로입니다. 어느 쪽인지 Proven이 정할 수 없어서, 이런 세계에서 나온 결과는 증명으로도 반례로도 " \
              "삼지 않습니다. 쓸 때마다 읽도록 블록으로 미루면 확인할 수 있습니다(예: inclusion: { in: ->(record) { 1900..Date.current.year } })."
            when :chance
              "무작위로 수를 뽑았습니다(#{shown} — #{relative(more[0].to_s)}). " \
              "#{"그 생성기는 이 블록 안에서 씨앗을 주어 만든 것이 아닙니다(씨앗 없이 만들었거나, 앱이 부팅할 때·클래스가 읽힐 때·앞선 걸음에서 만들어 둔 것입니다): 이번에 무슨 수를 낼 차례인지는 Proven이 따라가는 상태에 없고, 실제 앱에서는 프로세스마다, 그때까지 몇 번 뽑았느냐에 따라 다릅니다. " if shown.start_with?("Random#")}" \
              "#{"생성기에 씨앗으로 준 값이 지금 시각입니다(1970년부터 센 초·밀리초·마이크로초·나노초 가운데 하나로 읽힙니다). 그런 씨앗은 초가 바뀔 때마다 다른 값이라서, 그 생성기가 내는 수는 씨앗 없이 만든 생성기의 수와 마찬가지로 실행할 때마다 다릅니다. " if shown == Chance::TIMED}" \
              "#{"srand는 Ruby의 생성기에 씨앗을 주고, 그 전에 있던 씨앗(Ruby가 무작위로 정한 값)을 돌려줍니다. 그 뒤에 rand가 내는 수는 그 프로세스에서 그때까지 몇 번 뽑았느냐에 달려 있고, 그것은 Proven이 따라가는 상태에 없습니다. 정해진 수열이 필요하면 그 자리에서 씨앗을 주어 만든 생성기를 쓰세요(Random.new(42).rand(6)). " if shown.to_s.end_with?("srand")}" \
              "뽑힌 수에 따라 달라지는 일은 뽑을 때마다 다른 경우이고, " \
              "Proven은 그 경우들을 다 실행해 보지 못합니다(같은 걸음을 여러 번 다시 실행해 보지만, 백 번에 한 번 일어나는 쪽은 한 번도 안 나올 수 있습니다). " \
              "그래서 이런 세계는 증명됐다고 하지 않습니다. 고를 값을 행동의 인자로 받게 하면(예: action :roll, face: 1..6) 모든 경우를 실행합니다."
            when :database_chance
              "앱이 데이터베이스에게 무작위 값을 요청했습니다(#{shown}). " \
              "#{"이 INSERT가 값을 주지 않은 열을 데이터베이스가 기본값 random()으로 채웁니다. " unless what.to_s.match?(Runtime::CHANCE)}" \
              "실행할 때마다 달라질 수 있는 결과로는 모든 경우를 다 봤다고 말할 수 없습니다."
            when :time_ties
              "시각 열 #{shown}은(는) 초 아래를 여섯 자리(마이크로초)까지 담지 못하게 선언되어 있는데, 그 열의 값이 같은 행이 둘 이상 생겼습니다(#{more[0]}). " \
              "Proven의 시계는 읽을 때마다 1마이크로초씩만 흐르기 때문에, 실제로는 서로 다른 시각에 쓰일 행들이 이 열에서는 같은 시각을 갖습니다. " \
              "어느 쪽이 먼저인지에 기대는 코드를 실제와 다르게 실행했을 수 있어서, 이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. " \
              "행을 쓰는 행동을 travel 1.second로 시작하거나, 열을 datetime(6)으로 바꾸면 확인할 수 있습니다."
            when :cache
              "앱이 캐시에 값을 쓰거나, 캐시에 남아 있던 값을 읽었습니다(#{shown}, 키 #{cache_key(more[0])}). 캐시의 값은 데이터베이스 밖의 " \
              "상태라서 Proven이 걸음마다 되돌리지 못하고, 언제 채워졌는지에 따라 결과가 달라집니다. " \
              "#{without_cache(what, more[1])}"
            when :lasting_cache
              "앱이 캐시에 값을 쓰거나, 캐시에 남아 있던 값을 읽었습니다(#{shown}, 키 #{cache_key(more[0])}). 이 캐시 저장소의 값은 " \
              "프로세스가 끝나도 남아서, 한 실행이 남긴 값을 다른 실행이 읽습니다. Proven은 앱의 캐시를 비우지도 되돌리지도 않으므로, " \
              "이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. #{without_cache(what, more[1])}"
            when :clock_word
              "앱이 'now'라는 글자를 SQL에 값으로 건넸고(#{more[0].to_s.gsub(/\s+/, " ").strip[0, 120]}), " \
              "#{more[1] ? "그 뒤에 SQLite의 날짜 함수가 든 SQL이 실행됐습니다(#{shown})" : "이 데이터베이스에는 SQLite의 날짜 함수를 부르는 트리거나 뷰가 있습니다"}. " \
              "SQLite의 날짜 함수는 그 글자를 받으면 데이터베이스의 시계를 읽는데, 그 시계는 Proven이 멈춰 둔 시계를 따르지 않습니다. " \
              "행에 남은 그 글자가 날짜 함수에 닿았는지를 Proven은 알 수 없어서, 이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. " \
              "시각은 Ruby에서 만들어(Time.current) SQL에 넘기면 확인할 수 있습니다."
            when :index_layout
              "앱이 전문 검색 색인(fts5)에 딸린 표를 직접 읽거나 썼습니다(#{shown}). Proven은 색인을 '색인이 내주는 행'으로 상태에 넣고, " \
              "딸린 표(_data, _idx, _content, _docsize, _config)는 읽지도 되돌리지도 않습니다: 거기에는 색인이 어떤 조각들로 쓰였는지가 담기고, " \
              "그것은 같은 내용의 색인이라도 만들어진 경로마다 다릅니다. 그 표에 기대는 일을 실제와 다르게 탐색했을 수 있어서, " \
              "이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. 색인 자체에 묻도록(SELECT … FROM 색인 WHERE 색인 MATCH …) 적으면 확인할 수 있습니다."
            else
              "앱이 연결 하나에만 속한 저장소를 만들었습니다(#{shown}). 임시 테이블과 ATTACH한 데이터베이스의 내용은 Proven이 상태로 보지 못합니다."
            end)
        end
      end

      # ---- reproducing what was found ----------------------------------------

      # Nothing is reported as a counterexample (or as a witness) on the strength of
      # the search alone. Each one is run again from an empty database, step by
      # step, with no state restored behind the app's back - and in a process of
      # its own, which has run nothing but these very steps.
      def confirm
        wanted = []
        @candidates.each do |key, finding|
          wanted << (key.is_a?(Array) ? [key, finding, :failed, nil] : [key, finding, :ok, [key, :false]])
        end
        @witnesses.each { |number, finding| wanted << [number, finding, :ok, [number, :true]] }
        @check_errors.each { |number, finding| wanted << [[:error, number], finding, :ok, [number, :error]] }
        @problems.each_with_index do |problem, position|
          wanted << [[:problem, position], Finding.new(problem.path, nil, nil), nil, nil] if problem.path
        end

        wanted.each do |key, finding, ending, expected|
          @traces[key] = rerun(finding, ending, expected)
        rescue Unsupported, DefinitionError => error
          problem(error.is_a?(Unsupported) ? :unsupported : :definition, error.message)
        end
      end

      def rerun(finding, ending, expected)
        manner = finding.manner
        pace = lambda do
          keep_pace(USUAL_PACE, finding.pause) if finding.pause
          keep_manner(manner) if manner
        end
        trace, problems, reach = from_scratch(finding, ending, expected, &pace)
        problems.each { |found| problem(found.kind, found.message, found.path) }
        keeps_showing(trace, finding, ending, expected, &pace) if trace.reproduced && counted?(ending, expected)
        # On the way a rest ended just as a limit was up, and the limit was let be
        # first. In the app the rest may as well be: the run counts only if it
        # comes out the same that way.
        if trace.reproduced && counted?(ending, expected) && trace.tied
          other = lambda do
            pace.call
            @clock.ties = :sleeper
          end
          unless from_scratch(finding, ending, expected, &other).first.reproduced
            problem(:deadline, "#{tie_text(trace.tied)} 찾은 실행을 두 가지로 다시 해 봤더니, 제한 시간이 먼저일 때만 같은 일이 일어났습니다. #{TIED}",
              finding.path)
          end
        end
        if !(ending && trace.reproduced) then nil
        elsif finding.pause
          trace.pauses = keeps_paused(finding, ending, expected, reach - finding.pause * finding.path.size)
          # It showed with this pause and not with another: nothing to report as found.
          trace.reproduced = false unless trace.pauses
          @wavered = !trace.pauses
        else
          trace.manner = manner
          # (A clock that starts late has no room left for the slow pace.)
          keeps_pace(finding, ending, expected, reach, trace) unless manner&.first == :late
        end
        if ending && trace.reproduced && manner.nil? && finding.path.any?
          trace.apart, trace.slow = shows_apart?(finding, ending, expected)
          trace.apart = nil if trace.apart == false && by_chance?(trace) { shows_apart?(finding, ending, expected).first }
          # It does not show with a second before each step. Is that the time
          # between the steps - or the second the run began in? The same steps
          # once more, one right after the other, begun a second later.
          if trace.apart == false && trace.reproduced
            later = -> { from_scratch(finding, ending, expected) { pace.call; begin_later(1) }.first.reproduced }
            trace.bound = (@began || @instant).to_i unless later.call || by_chance?(trace, &later)
          end
        end
        trace
      end

      # From here on this process begins its runs +seconds+ later than it would have.
      def begin_later(seconds)
        @began = (@began || @instant) + seconds
        @clock.origin = @began.to_i
      end

      # Is the run one whose outcome would be reported as found - a counterexample,
      # a witness? (And not one that only shows where a problem or an error arose.)
      def counted?(ending, expected)
        ending && !(expected && expected[1] == :error) ? true : false
      end

      # What was found has shown again from scratch, once. One such run tells
      # little. If what happened hangs on something that differs from one run to
      # the next - a number the app drew, a token it made, the order in which the
      # database gives rows that it was asked for at random - it happens in a share
      # of all runs, and that same share of all second runs shows it again:
      # something that happens one time in two would be reported every other time,
      # and whoever takes the steps written in the report would see it every other
      # time. Not all of this can be heard where it happens (see Chance), so it is
      # asked of every run that is to count, whatever was heard in it.
      #
      # Every process has luck of its own (Ruby seeds its generator anew after a
      # fork; what was handed down is another matter - see from_scratch). So the
      # run is made again, each time in one more process, until it has been made
      # CONFIRMING_RUNS times in all or has come out otherwise once. Only what
      # showed every time counts. That is no proof that luck plays no part: a run
      # that shows what it shows seven times in ten gets through about one time in
      # a thousand (0.7 to the 19th), one that shows it nine times in ten about
      # one time in seven. It says that whoever takes the steps will all but
      # always see the same - and the report says how it was found out.
      #
      # The trace is told how it went: [how often it showed, how often it was run].
      #
      # Where the app made a generator with the time for a seed (see
      # Chance.timed), runs that begin in one second all have the same luck. So
      # each of these begins a minute after the one before: what shows in all of
      # them does not hang on that seed.
      def keeps_showing(trace, finding, ending, expected, &pace)
        same = 1
        made = 1
        while made < CONFIRMING_RUNS
          made += 1
          minutes = made - 1
          way = trace.timed ? -> { pace&.call; begin_later(minutes * 60) } : pace
          break unless from_scratch(finding, ending, expected, &way).first.reproduced

          same += 1
        end
        trace.runs = [same, made]
        trace.reproduced = false unless same == made
      end

      # A run that showed the same thing every time has come out otherwise once
      # when it was made in another way: more slowly, with a second before each
      # step. Was it the way it was made, or the luck of that one run? It is made
      # twice more in that way (the block makes it, and says whether it showed).
      # If it shows either time, it was luck - and the run is one that does not
      # show every time (true).
      def by_chance?(trace)
        return false unless trace.runs

        shown = 2.times.count { yield }
        return false if shown.zero?

        trace.runs = [trace.runs[0] + shown, trace.runs[1] + 3]
        trace.reproduced = false
        true
      end

      # What was found has shown again from scratch, its steps one right after the
      # other. Does it show as well when a second passes before each of them - as
      # it would for somebody who takes the steps by hand? The answer is told with
      # the finding, which is one either way: true or false - or nil if it could
      # not be found out, and then what kept it from being found out, in words.
      #
      # A run in which one of the steps could not be taken at all (a job that was
      # not there to be run), or that broke off, has not shown what a second
      # between the steps does: that is not found out either. (A job is looked
      # for by what it is but for its times. One that carries something made of
      # the time - "10:00:01" as a string - is another job a second later: it may
      # well be there, and do the same.)
      def shows_apart?(finding, ending, expected)
        trace = from_scratch(finding, ending, expected) do
          keep_pace(USUAL_PACE, finding.pause) if finding.pause
          keep_manner(MANNERS[:passing])
        end.first
        return [true, nil] if trace.reproduced
        return [nil, "끝까지 실행하지 못했습니다(#{trace.message})"] unless trace.steps.size == finding.path.size

        missing = trace.steps.index { |step| step.outcome.kind == :missing }
        return [false, nil] unless missing

        unless trace.steps[missing].step.is_a?(Runtime::JobStep)
          return [nil, "#{missing + 1}번째 걸음을 실행할 수 없었습니다(#{trace.steps[missing].outcome.message})"]
        end

        [nil, "#{missing + 1}번째 걸음의 작업을 큐에서 찾지 못했습니다(그때는 그 작업이 큐에 들어가지 않았거나, 작업의 인자에 시각으로 만든 값이 있어서 " \
              "다른 작업이 되었습니다)"]
      rescue Unsupported, DefinitionError => error
        [nil, "끝까지 실행하지 못했습니다(#{error.message})"]
      end

      # A run that was found with a pause before each step has shown again from
      # scratch. It counts only if it does not hang on how long the pause is, or on
      # how fast the clock moves within a step: so it is made twice more, each time
      # in one more process - at the slow pace (every reading about a millisecond
      # from the one before, as well) and with a pause many times as long (and the
      # readings two microseconds apart, so that their digits are other ones too).
      # Returns the three paces if it came out the same at each, nil otherwise.
      # +readings+: how often the run read the clock.
      def keeps_paused(finding, ending, expected, readings)
        steps = finding.path.size
        slow = slow_pace(readings, steps) or return nil
        long = [room / 2 / (steps + 1), LONG_PAUSE].min
        long -= long % 2
        return nil unless long >= SLOW * 2 && 2 * (readings + 1) + long * (steps + 1) <= Clock::LIMIT

        paces = [[1, finding.pause], slow, [2, long]]
        same = paces.drop(1).all? do |stride, gap|
          from_scratch(finding, ending, expected) { keep_pace([stride, 0], gap) }.first.reproduced
        end
        same ? paces : nil
      end

      # Runs the finding from an empty database in a process of its own, at the pace
      # the block sets. Returns the trace, the problems noted on the way, and how
      # far the clock got.
      #
      # Where the step properties' look before the last step loaded code of the
      # app, that process had more loaded at the last step than the app would have
      # had (see Runtime#looked). Then one more process makes the run without
      # looking, and is told what the first one saw there; it is that one's run
      # that counts.
      def from_scratch(finding, ending, expected, &pace)
        worlds = worlds_of(finding)
        run = lambda do |seen|
          in_child("재현") do
            noted = @problems.size
            # (What is reported as found is found with bytes nobody chose - see Tokens -
            # and with ids that carry the time they are made at, as in the app - see
            # Clock#stamp.)
            @runtime.fresh_tokens = true
            @clock.moving = true
            pace&.call
            trace = reproduce(finding, ending, expected, seen, worlds)
            note_unseen
            # A run in which the app drew from a generator this process was handed
            # shows nothing by coming out the same: the process that found it was
            # handed the same generator in the same place (see Chance.inherited).
            # (This is about what would be reported as found - a counterexample, a
            # witness. A run that only shows where a problem or an error arose is
            # shown as it went.)
            if trace.reproduced && counted?(ending, expected) && (luck = Chance.inherited)
              trace.inherited = luck
              trace.reproduced = false
            end
            drew = @runtime.unseen[:chance]
            trace.drew = [drew[0].to_s, relative(drew[1].to_s)] if drew
            trace.timed = Chance.timed&.then { |what, where| [what, relative(where)] }
            trace.tied = @clock.tied
            [trace, @problems.drop(noted), @clock.peak, (@runtime.looked unless seen)]
          end
        end
        trace, problems, reach, seen = run.call(nil)
        trace, problems, reach, = run.call(seen) if seen
        [trace, problems, reach]
      end

      # What the search found has shown again from scratch. Once more, in one more
      # process, with the clock moving on about a millisecond at each reading
      # instead of a microsecond. Something that shows at one pace and not at the
      # other happens or does not happen in the real app depending on how long its
      # steps take: a matter of timing, which is neither a counterexample nor a
      # proof of anything.
      def keeps_pace(finding, ending, expected, reach, trace)
        stride, gap = slow_pace(reach, finding.path.size)
        return unless stride
        return if @problems.any? { |problem| problem.kind == :rhythm }

        # (Where ids carry the time they were made at, once more at the pace real
        # life keeps most: a millisecond or so before every step, and within a
        # step no more than in the search. There an id is later than what was
        # read in the steps before it, and not later than what was read just
        # before it - see audit_stamps.)
        strides = @stamped_ids ? [stride, 1] : [stride]
        stride = strides.find do |one|
          slowly = lambda do
            from_scratch(finding, ending, expected) do
              keep_pace([one, 0], gap)
              keep_manner(finding.manner) if finding.manner
            end.first.reproduced
          end
          next false if slowly.call
          return if by_chance?(trace, &slowly)

          true
        end
        return unless stride

        problem(:rhythm,
          "탐색이 찾은 실행을 빈 데이터베이스에서 처음부터 다시 실행하니, #{finding.manner ? "" : "걸음들을 곧바로 이어 실행하고 "}시계가 한 번 읽을 " \
          "때마다 1마이크로초씩 흐를 때는 같은 일이 " \
          "일어났지만 걸음마다 그 앞에 #{with_commas(gap)}마이크로초를 두고 읽을 때마다 #{with_commas(stride)}마이크로초씩 흐를 때는 일어나지 않았습니다" \
          "(#{finding.path.empty? ? "setup만 실행한 시작 상태" : "걸음: #{finding.path.map(&:to_s).join(" → ")}"}). 실제 앱에서는 걸음들이 " \
          "얼마나 빨리 이어지느냐에 따라 일어나기도 하고 안 일어나기도 한다는 뜻이라, 반례로도 증거로도 삼지 않습니다. 앱이 같은 초 안의 " \
          "두 시각에서 '어느 쪽이 먼저인가' 말고 다른 것(밀리초로 깎은 값, 두 시각 사이의 거리)을 쓰는지 살펴보세요.#{STAMPED_RHYTHM if @stamped_ids}")
      end

      STAMPED_RHYTHM = " 이 세계에서는 시각을 앞에 담는 id(uuid_v7)가 만들어집니다. 그런 id에는 만든 때의 밀리초가 담깁니다: 같은 밀리초에 만든 " \
        "id들은 순서가 무작위이고 그 밀리초에 읽은 시각보다 이르며, 1밀리초라도 뒤에 만든 id는 더 뒤에 오고 먼저 읽은 시각보다 나중입니다. " \
        "id의 순서(order(:id), first·last)나 id에서 읽어 낸 시각에 기대는 코드는 그래서 걸음이 얼마나 빨리 이어지느냐에 따라 달라집니다."
      private_constant :STAMPED_RHYTHM

      # +ending+ is how the last step must end for the run to count as the same run
      # (nil: any way). Every step before it must run to its end, as it did in the
      # search. +expected+ is the check that must then answer as it did: [number, status].
      #
      # +seen+: what the step properties read before the last step in another
      # process that made this run, and the state they read it in (see
      # from_scratch). This process then does not look there itself; what it was
      # told counts only if it came to the very same state.
      #
      # +worlds+: the worlds the steps were listed in (see worlds_of).
      def reproduce(finding, ending, expected, seen = nil, worlds = nil)
        steps = @runtime.replay(@began || @instant, finding.path, look: seen.nil?, worlds: worlds)
        kinds = steps.map { |step| step.outcome.kind }
        same_run =
          if ending.nil? then kinds.none?(:missing)
          elsif ending == :ok then kinds.all?(:ok)
          else kinds[0...-1].all?(:ok) && kinds.last == ending
          end
        evidence =
          if !same_run then nil
          elsif expected
            # The state must be one the proof's bounds let in, this time too.
            inside = properties(:bound).all? { |bound, _| @runtime.check(bound).status == :true }
            check =
              if !inside then nil
              elsif @properties[expected[0]].kind == :step
                # What the last step did is what was found, not where it led.
                sights = seen ? (seen.first if seen.last == @runtime.key_before_last) : @runtime.sights_before_last
                answer = sights && @runtime.compare(sights).find { |number, *| number == expected[0] }
                answer && Runtime::Check.new(*answer.drop(1))
              else
                @runtime.check(@properties[expected[0]])
              end
            check && check.status == expected[1] ? check : nil
          elsif ending == :failed then steps.last.outcome
          else true
          end
        message = evidence.respond_to?(:message) ? evidence.message : finding.message
        location = evidence.respond_to?(:location) ? evidence.location : finding.location
        Verdict::Trace.new(steps, message || finding.message, location || finding.location, evidence ? true : false)
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if Runtime.passes_through?(error)

        Verdict::Trace.new([], "다시 실행하는 중에 실패했습니다: #{error.class}: #{error.message}", nil, false)
      end

      # The world each step of +finding+ was listed in (see Runtime#world), by the
      # step's position; nil where it is not known. For what the search found,
      # those are the states of the search on the way; a real execution brings
      # its own (see visit). A run that is made again from scratch has other
      # values wherever one is drawn anew in every run, and a step that was given
      # such a value is given the one standing in its place (Runtime#step_as_here).
      def worlds_of(finding)
        return finding.worlds if finding.worlds

        @edges ||= @transitions.to_h { |transition| [[transition.from, transition.step.key], transition] }
        arrivals = (@reached ||= @nodes.to_h { |known| [known.key, known] })
        node = @nodes.first
        finding.path.map do |step|
          world = node && [node.snapshot, node.scene, node.key.first]
          transition = node && @edges[[node.id, step.key]]
          node = transition && arrivals[transition.key]
          world
        end
      end

      # ---- looking for a real execution --------------------------------------

      # The search rests on one assumption: a step taken from a state does the same
      # thing every time. When that turned out not to hold - something the search
      # found did not happen again from scratch, a step ended differently the second
      # time, a cache kept a value - the app carries state the search cannot see,
      # and what the search saw is no ground for a proof or for a counterexample.
      #
      # What can still be done is to live through real executions one by one, the
      # way the app would: each in a process that has run nothing else, from an
      # empty database, with nothing put back on the way. The shortest first, and
      # every one of a length before any longer one, for as long as PURSUIT allows.
      # A violation met on the way is real, and is confirmed like any other, by one
      # more run from scratch. Meeting none proves nothing.
      #
      # One liberty is taken with that order. The steps the search had trouble with
      # (the one that ended differently, the one that reached for the cache) are the
      # likely last step of a violation, so an execution that ends in one of them is
      # run as soon as the execution before it has been.
      #
      # The same is done, in another way, for a world that turned out to depend on
      # how far apart its times lie (a problem of the kind +pace+). The search let
      # a microsecond pass at each reading of the clock and none between two
      # steps, so every time of a run lay within one millisecond; in real life a
      # step comes a good while after the one before. So here the executions are
      # lived through with SLOW microseconds passing before each step. A violation
      # met that way counts once it has shown again from scratch at that pace and
      # at two others - with every reading a millisecond apart as well, and with a
      # much longer pause (see keeps_paused): then it is what happens when the
      # steps are taken with any pause between them that a person would make.
      #
      # And for a world that did something else when a second passed before each
      # step, or when its clock started late in a second (problems of the kinds
      # +passing+ and +phase+): there the executions are lived through in that
      # very manner (see MANNERS), and a violation met counts once it has shown
      # again from scratch in the same manner.
      #
      # None of it is done once the search has stopped at a counterexample that
      # then showed again from scratch: the search itself goes no further after
      # one, unless it was asked to (--keep-going).
      def pursue
        return if !@keep_going && hidden_state_suspected? && @candidates.any? { |key, _| @traces[key]&.reproduced }

        if hidden_state_suspected? then @pausing = nil
        elsif pace_suspected? then @pausing = SLOW
        elsif (@manner = suspected_manner) then @pausing = nil
        else return
        end

        @unsettled = unsettled
        @pursuit = Result::Pursuit.new(0, 0, false, @pausing, @manner, 0)
        @listed = {}
        suspects = suspicious_steps
        longest = [PURSUIT[:steps], @nodes.map(&:depth).max.to_i].max
        visited = {}
        queue = [[]]
        cut = false
        catch(:enough) do
          until queue.empty?
            path = queue.first # it stays in the queue until all that follows it is in there too
            visit(path, visited).each do |step|
              next cut = true if path.size >= longest

              longer = path + [step]
              queue << longer
              visit(longer, visited) if suspects.include?(step.key)
            end
            queue.shift
          end
          @pursuit.depth = longest if cut
          @pursuit.exhausted = !cut && @pursuit.broken.zero?
        end
        # Stopped on the way. Every execution shorter than the first one still in
        # the queue has been run; those of its own length too, if none of them is left.
        if (length = queue.first&.size)
          done = queue.take_while { |path| path.size == length }.all? { |path| visited.key?(path.map(&:key)) }
          @pursuit.depth = [done ? length : length - 1, 0].max
        end
      rescue Unsupported, DefinitionError => error
        problem(error.is_a?(Unsupported) ? :unsupported : :definition, error.message)
      end

      # Runs the execution +path+ (once) and returns the steps that can follow it.
      def visit(path, visited)
        visited.fetch(path.map(&:key)) do |key|
          limit = [PURSUIT[:seconds], @budget[:seconds]].min
          @pursuit_began ||= now
          throw :enough if @unsettled.empty? || @pursuit.paths >= PURSUIT[:paths] || now - @pursuit_began >= limit
          throw :enough if @problems.any? { |problem| problem.kind == :rhythm }

          # The world each step of this execution was listed in, by the execution
          # that ended there.
          listed = path.each_index.map { |length| @listed[path.first(length).map(&:key)] }
          found, onward, world = real_run(path, nil, listed)
          # The look before the last step loaded code (see follow): once more, without it.
          found, onward, world = real_run(path, onward, listed) if found == :looked
          @listed[key] = world
          # Not the execution that was asked for (see follow): nothing goes on from it.
          if onward == :broken
            @pursuit.broken += 1
            onward = []
          end
          found.each_value do |finding|
            finding.pause = @pausing
            finding.manner = manner_for(finding.path)
            finding.worlds = listed.first(finding.path.size)
          end
          @pursuit.paths += 1
          caught = found.select { |property, finding| @unsettled.include?(property) && adopt(property, finding) }
          @unsettled -= caught.keys
          @unsettled = @unsettled.reject { |property| closed?(property) }
          throw :enough if !@keep_going && caught.keys.any? { |property| violation?(property) }

          visited[key] = onward
        end
      end

      # One real execution, in a process of its own (see follow). What it found is
      # told whether the app drew a number at random on the way.
      def real_run(path, seen = nil, listed = nil)
        in_child("실제 실행") do
          @runtime.fresh_tokens = true
          @clock.moving = true
          found, onward, world = follow(path, @unsettled, seen, listed)
          drew = @runtime.unseen[:chance]
          found.each_value { |finding| finding.drew = [drew[0].to_s, relative(drew[1].to_s)] } if drew && found.is_a?(Hash)
          [found, onward, world]
        end
      end

      def suspicious_steps
        steps = @problems.filter_map { |problem| problem.path&.last&.key if %i[unrepeatable pace passing phase stamps stamps_near].include?(problem.kind) }
        steps += (@candidates.to_a + @witnesses.to_a).filter_map { |key, finding| finding.path.last&.key unless @traces[key]&.reproduced }
        (steps + @cache_users).uniq
      end

      def hidden_state_suspected?
        return false if @problems.any? { |problem| DISTORTED.include?(problem.kind) || UNSTARTABLE.include?(problem.kind) }

        @problems.any? { |problem| HIDDEN.include?(problem.kind) } ||
          (@candidates.keys + @witnesses.keys).any? { |key| !@traces[key]&.reproduced }
      end

      # Did the world do something else when its times lay further apart - and
      # nothing worse?
      def pace_suspected?
        return false if @problems.any? { |problem| DISTORTED.include?(problem.kind) || UNSTARTABLE.include?(problem.kind) }

        # (Or ids that carry their time made a difference when the steps followed
        # each other within one second: see audit_stamps.)
        @problems.any? { |problem| %i[pace stamps_near].include?(problem.kind) }
      end

      # The other manner to live in, if the world did something else at other times
      # - and nothing worse.
      def suspected_manner
        return nil if @problems.any? { |problem| DISTORTED.include?(problem.kind) || UNSTARTABLE.include?(problem.kind) }

        kind = @problems.map(&:kind).find { |found| MANNERS.key?(found) }
        # Where the proof leaves open when its world begins, an app that sorts its
        # times into slots is met where a slot ends: the clock is set for each
        # execution (see manner_for), as it was for each walk of audit_seconds.
        kind == :passing && @aligned ? [*MANNERS[kind], :aligned].freeze : MANNERS[kind]
      end

      # (for a manner that says in which second its run begins)
      def began_text(manner)
        return "" unless manner[2].is_a?(Integer)

        " 실행마다 마지막 걸음이 분이 바뀐 직후에 오도록 시계를 맞췄고(시각을 구간으로 묶어 쓰는 앱은 구간이 바뀌는 곳에서 달라집니다), " \
          "이 실행은 #{Time.at(manner[2]).utc.strftime("%Y-%m-%d %H:%M:%S UTC")}에 시작했습니다."
      end

      # Everything that has no answer yet which a real execution could give.
      def unsettled
        keys = (properties(:always) + properties(:step) + properties(:sometimes)).map { |_, number| number }
        keys += @definition.actions.map { |action| [:action, action.name] }
        keys.reject { |key| @traces[key]&.reproduced || @check_errors.key?(key) || closed?(key) }
      end

      def violation?(key)
        key.is_a?(Array) || @properties[key].kind != :sometimes
      end

      # Runs +path+ from an empty database. Returns the properties (of +wanted+) that
      # its end settles, each with the finding, and the steps that could come next.
      #
      # The step properties look at the world before the last step. If that look
      # loads code of the app, the last step would be taken by a process that has
      # more loaded than the app would have had: the run is given up there, and
      # [:looked, what was seen and in which state] is returned instead. The caller
      # has the run made again by a process that is told what was seen (+seen+)
      # and does not look.
      #
      # Each step of +path+ was listed by another execution, in the world it had
      # come to (+listed+: see Runtime#world, by the step's position). A step
      # whose argument a model, a scope or a block chose is a step of this
      # execution if this one has come to that very state too, or if the world it
      # has come to offers the step all the same - with the values that are drawn
      # anew in every process (an id, a token) being the ones this process drew
      # (see Runtime#step_as_here). Otherwise this execution is not the one that
      # was asked for (:broken), like one whose step did not end as before.
      #
      # Returns, with the steps that can come next, the world they were listed in.
      def follow(path, wanted, seen = nil, listed = nil)
        found = {}
        keep_pace(USUAL_PACE, @pausing) if @pausing
        keep_manner(manner_for(path)) if @manner
        @runtime.start(@began || @instant)
        last = nil
        sights = nil
        path.each_with_index do |step, position|
          if position == path.size - 1 && properties(:step).any?
            if seen
              sights = seen.first if seen.last == state_key(@database.snapshot)
            else
              loaded = @runtime.autoloads
              sights = @runtime.sights
              return [:looked, [sights, state_key(@database.snapshot)]] if @runtime.autoloads > loaded
            end
          end
          here = @runtime.step_as_here(step, listed && listed[position], trusted: true)
          return [found, :broken] unless here

          last = @runtime.perform(here, weigh: false)
          next if last.completed?

          # An assertion that failed is found for the steps that were taken, as far
          # as they were taken.
          key = [:action, step.action] if last.kind == :failed && step.is_a?(Runtime::Step)
          found[key] = Finding.new(path.first(position + 1), last.message, last.location) if key && wanted.include?(key)
          # A step before the last one ended otherwise than in the execution this
          # one follows on from (which listed the next step after it ran to its
          # end), or a step could not be taken at all (the record it was to be given
          # is not there: one with an id that is drawn anew in every process). This
          # is not the execution that was asked for, and it is not counted as that.
          return [found, position == path.size - 1 && last.kind != :missing ? [] : :broken]
        end
        return [found, []] unless properties(:bound).all? { |bound, _| @runtime.check(bound).status == :true }

        held = sights ? @runtime.compare(sights) : []
        wanted.each do |key|
          next if key.is_a?(Array)

          property = @properties[key]
          if property.kind == :step
            _, status, message, location = held.find { |number, *| number == key }
            found[key] = Finding.new(path, message, location) if status == :false
            next
          end

          check = @runtime.check(property)
          if property.kind == :always
            found[key] = Finding.new(path, check.message, check.location) if check.status == :false
          elsif check.status == :true
            found[key] = Finding.new(path, nil, nil)
          end
        end
        [found, @runtime.steps, @runtime.world]
      end

      # A finding from a real execution counts once it has been run from scratch
      # again, like any other. Returns true if it then stands.
      #
      # For each property, one real execution is put to the test of being made
      # again and again (see keeps_showing), and no more. A break that hangs on
      # luck gets through that test now and then - the more often the longer the
      # execution, if every step of it tempts luck - and would get through it for
      # certain if every execution that showed the break were given a try. Two real
      # executions of the same steps are made alike: each in a process that has run
      # nothing else, from an empty database. Once one has shown the break and the
      # other has not (be it the very first time it was made again), that property
      # is one that hangs on luck here, and no execution settles it any more. What
      # was seen is told all the same (see fickle_run_text).
      def adopt(key, finding)
        return false if closed?(key)

        witness = !violation?(key)
        @wavered = false
        trace = rerun(finding, key.is_a?(Array) ? :failed : :ok, key.is_a?(Array) ? nil : [key, witness ? :true : :false])
        (@wavering ||= {})[key] ||= finding if @wavered
        (@lucky ||= {})[key] ||= [finding, trace.inherited] if trace.inherited
        if !trace.reproduced && !trace.inherited && !@wavered
          (@fickle ||= {})[key] = [finding, trace.runs, trace.drew || finding.drew, trace.timed]
        end
        return false unless trace.reproduced

        (witness ? @witnesses : @candidates)[key] = finding
        @traces[key] = trace
        @hunted[key] = true
      end

      # Is the property one that no real execution can settle any more: has a real
      # execution shown it and then, made again, not shown it every time - or has
      # what the search found shown again from scratch, and then not every time?
      # (What the search found and the first run from scratch did not show is
      # another matter: that may be something the searching process had kept.)
      def closed?(key)
        return true if @fickle&.key?(key)

        trace = @traces[key]
        trace && trace.runs && !trace.reproduced ? true : false
      end

      # LATE as the fraction of a second it is: "0.6".
      def late_text(microseconds)
        format("%.6f", microseconds / 1_000_000.0).sub(/0+\z/, "")
      end

      def pursuit_text
        return "" unless @pursuit

        reach =
          if @pursuit.broken.to_i.positive? then Result.broken_text(@pursuit.broken)
          elsif @pursuit.exhausted then "이 세계에서 걸음을 이어 갈 수 있는 순서 전부를 한 번씩"
          elsif @pursuit.depth.positive? then "#{@pursuit.depth}걸음 이하의 순서는 모두 한 번씩"
          else "한 걸음짜리도 다 보지는 못함"
          end
        "실제 실행 #{@pursuit.paths}개(#{reach})"
      end

      # ---- verdicts ----------------------------------------------------------

      def result
        verdicts = []
        properties(:always).each { |property, number| verdicts << always_verdict(:always, property, number) }
        properties(:step).each { |property, number| verdicts << always_verdict(:step, property, number) }
        properties(:sometimes).each { |property, number| verdicts << sometimes_verdict(property, number) }
        @definition.actions.each do |action|
          verdict = action_verdict(action)
          verdicts << verdict if verdict
        end

        Result.new(
          proof: @proof.label,
          file: @proof.source_file,
          world: Result::World.new(
            @initial_rows,
            @definition.actions.map { |action| [action.name, action.domains.transform_values(&:description)] },
            properties(:bound).map { |bound, _| bound.description },
            @instant,
            @job_classes.dup,
            @scheduled_jobs ? true : false,
            @definition.tokens ? true : false,
            @stamped_ids ? true : false
          ),
          stats: Result::Stats.new(
            @nodes.size, @transitions.size, @cut.dup, @nodes.map(&:depth).max || 0, @closed, @stopped,
            @complete_depth, @rechecked, @action_stats.dup, elapsed, @rechecked_checks, @audited, @fresh_starts, @pursuit,
            @fresh_runs, @redrawn, @shape_count, (varied if @limited), @walked, @walked_runs, @pace&.first, @pace&.last,
            @unloaded, @unloaded_groups, @load_walks, @stood_in, @apart, @apart_runs, @late, @aligned, @waits, @anew,
            (@nodes.group_by(&:depth).sort.map { |_, found| found.size } if @limited), @stamped
          ),
          verdicts: verdicts,
          problems: @problems.each_with_index.map { |problem, position| [problem, @traces[[:problem, position]]] },
          notes: notes
        )
      end

      NOT_REPRODUCED = "탐색 중에는 나타났지만, 새 프로세스에서 빈 데이터베이스로 처음부터 다시 실행하니 재현되지 않았습니다. " \
        "재현되지 않는 것은 반례로 보고하지 않습니다. 실행할 때마다 달라지는 코드(무작위로 뽑는 값)나, 다른 경로를 실행하다 프로세스에 남은 것(메모이제이션, 클래스 변수, 전역 변수)이 " \
        "결과를 바꿨을 수 있습니다."

      # For what must hold in every state (:always) or across every step (:step).
      def always_verdict(kind, property, number)
        location = source(property.block)
        return found(kind, property, number, :refuted, location) if @candidates.key?(number)
        return errored(kind, property, number, location) if @check_errors.key?(number)

        status, reasons = standing(kind, number)
        verdict(kind, property, status, reasons: reasons, location: location)
      end

      def sometimes_verdict(property, number)
        location = source(property.block)
        return found(:sometimes, property, number, :proved, location) if @witnesses.key?(number)
        return errored(:sometimes, property, number, location) if @check_errors.key?(number)

        status, reasons = standing(:sometimes, number)
        case status
        when :proved
          verdict(:sometimes, property, :refuted, location: location,
            reasons: ["이 세계가 닿을 수 있는 상태 #{@nodes.size}개를 모두 확인했지만 한 번도 참이 되지 않았습니다."])
        when :proved_within_bounds
          verdict(:sometimes, property, :unknown, location: location,
            reasons: ["범위 안의 상태 #{@nodes.size}개에서는 한 번도 참이 되지 않았습니다. 범위 밖에서 참이 되는지는 확인하지 않았습니다."])
        else
          verdict(:sometimes, property, :unknown, reasons: reasons, location: location)
        end
      end

      # Assertions written inside an action are a property too: they must hold every
      # time the action runs.
      def action_verdict(action)
        key = [:action, action.name]
        stats = @action_stats[action.name] || NO_RUNS
        return nil if stats.assertions.zero? && !@candidates.key?(key)

        property = Proof::Property.new(:action, "행동 #{action.name} 안의 단언은 언제나 통과한다", action.block)
        location = source(action.block)
        return found(:action, property, key, :refuted, location) if @candidates.key?(key)

        status, reasons = standing(:action, key)
        verdict(:action, property, status, reasons: reasons, location: location)
      end

      # Something was found during the search. It only counts if the from-scratch
      # run showed it again; otherwise the honest answer is "unknown".
      def found(kind, property, key, status, location)
        trace = @traces[key]
        what = kind == :sometimes ? ["참이 되는 경우", "증거", "참이 되는"] : ["깨지는 경우", "반례", "깨지는"]
        if !trace&.reproduced
          reasons = [
            if trace&.inherited
              "탐색 중에 나타났고, 새 프로세스에서 빈 데이터베이스로 처음부터 다시 실행해도 같았습니다. 하지만 #{inherited_text(kind, trace.inherited)}"
            elsif trace&.runs
              "탐색 중에 나타났고, 새 프로세스에서 빈 데이터베이스로 처음부터 다시 실행했을 때도 같았습니다. 하지만 " \
                "#{fickle_text(kind, trace.runs, trace.drew, trace.timed)}"
            else
              NOT_REPRODUCED
            end
          ]
          if @lucky&.key?(key)
            reasons << lucky_text(kind, key, again: trace&.inherited)
          elsif @fickle&.key?(key)
            reasons << fickle_run_text(kind, key)
          elsif @pursuit && @pursuit.paths.positive?
            reasons << "그래서 #{pursuit_text}를 각각 새 프로세스에서 빈 데이터베이스로 실행해 봤지만, 이 성질이 #{what[2]} 실행은 찾지 못했습니다."
          end
          verdict(kind, property, :unknown, trace: trace, reasons: reasons, location: location)
        elsif @problems.any? { |problem| DISTORTED.include?(problem.kind) }
          verdict(kind, property, :unknown, trace: trace, location: location, suspect: true, reasons: [
            "#{what[0]}가 나왔고 처음부터 다시 실행해도 같았습니다. 하지만 이 세계는 실제 앱과 다르게 실행됐을 수 있어서" \
            "(아래 '문제' 참고), 그 결과를 #{what[1]}로 삼지 않습니다."
          ])
        elsif @hunted[key] && trace.pauses
          paces = trace.pauses.map { |stride, gap| "#{with_commas(gap)}마이크로초(시계는 읽을 때마다 #{with_commas(stride)}마이크로초)" }
          verdict(kind, property, status, trace: trace, location: location, reasons: [
            "이 #{what[1]}는 탐색이 아니라, 걸음과 걸음 사이에 시간이 흐르게 한 실제 실행에서 찾았습니다. 탐색의 시계는 읽을 때마다 1마이크로초씩만 " \
            "흘러서 한 실행의 시각들이 모두 같은 밀리초 안에 있는데, 이 앱은 시각들이 더 떨어져 있으면 다르게 동작합니다(아래 '문제'). 실제로는 걸음과 " \
            "걸음 사이에도 시간이 흐르므로, 걸음마다 그 앞에 #{with_commas(trace.pauses.first.last)}마이크로초를 두고 실제 실행을 짧은 것부터 하나씩, 각각 " \
            "새 프로세스에서 빈 데이터베이스로 실행했습니다. 찾은 실행은 걸음 앞에 두는 시간을 #{paces.join(", ")}로 바꿔 가며 처음부터 다시 " \
            "실행해도 모두 같았습니다. (읽을 때마다 1마이크로초씩만 흐르는 탐색의 시계에서는 나타나지 않았습니다.)"
          ])
        elsif @hunted[key] && trace.manner
          verdict(kind, property, status, trace: trace, location: location, reasons: [
            if trace.manner.first == :apart
              "이 #{what[1]}는 탐색이 아니라, 걸음마다 그 앞에 #{trace.manner[1]}초를 두고 한 실제 실행에서 찾았습니다. " \
              "#{unseen_passing.first}는데, 이 앱은 걸음 사이에 1초가 지나면 다르게 동작합니다(아래 '문제'). " \
              "그래서 걸음마다 그 앞에 #{trace.manner[1]}초를 두고 실제 실행을 짧은 것부터 하나씩, 각각 새 프로세스에서 빈 데이터베이스로 " \
              "실행했고, 찾은 실행은 같은 방식으로 처음부터 다시 실행해도 같았습니다.#{began_text(trace.manner)} " \
              "(#{one_second? ? "걸음들이 같은 1초 안에 이어지는 탐색" : "걸음과 걸음 사이에 1초가 지나는 일이 없는 탐색"}에서는 나타나지 않았습니다.)"
            else
              "이 #{what[1]}는 탐색이 아니라, 시계를 초의 뒷부분(#{late_text(trace.manner[1])}초 지난 때)에서 시작한 실제 실행에서 찾았습니다. " \
              "탐색의 시계는 초의 맨 앞에서 시작하는데, 이 앱은 초 안의 어디쯤에서 실행되느냐에 따라 다르게 동작합니다(아래 '문제'). 그래서 " \
              "시계를 거기서 시작해 실제 실행을 짧은 것부터 하나씩, 각각 새 프로세스에서 빈 데이터베이스로 실행했고, 찾은 실행은 같은 방식으로 " \
              "처음부터 다시 실행해도 같았습니다. (초의 맨 앞에서 시작하는 탐색에서는 나타나지 않았습니다.)"
            end
          ])
        elsif @hunted[key]
          verdict(kind, property, status, trace: trace, location: location, reasons: [
            "이 #{what[1]}는 탐색이 아니라 실제 실행에서 찾았습니다. 이 세계에서는 '같은 상태에서 같은 걸음은 늘 같은 결과를 낸다'는 " \
            "탐색의 전제가 맞지 않아서(데이터베이스 밖에 남는 상태가 있거나, 무작위로 뽑힌 값이 어느 값인지에 앱이 기대는 것으로 보입니다) " \
            "탐색이 본 것을 믿을 수 없었습니다. 그래서 실제 실행을 짧은 것부터 하나씩, 각각 새 프로세스에서 빈 데이터베이스로 실행했습니다."
          ])
        else
          verdict(kind, property, status, trace: trace, location: location)
        end
      end

      def errored(kind, property, number, location)
        error = @check_errors.fetch(number)
        verdict(kind, property, :unknown, reasons: ["#{error.message} (#{error.location})"],
          trace: @traces[[:error, number]], location: location)
      end

      # What can be said about a property that nothing was found against (or, for
      # "sometimes", for).
      def standing(kind, key = nil)
        reasons = @problems.map(&:message)
        failed = @candidates.keys.filter_map { |key| key.last if key.is_a?(Array) }
        # (A real execution did show it, and is not counted: told further down.)
        shown = @lucky&.key?(key) || @fickle&.key?(key)
        if @stopped
          reasons << "#{@stopped}. #{reached(kind)}#{pursued(kind, shown)}"
        elsif failed.any?
          # A failed assertion ends its block on the spot. Whatever the rest of the
          # block would have done, and every state after that, was never seen.
          reasons << "행동 #{failed.join(", ")} 안의 단언이 실패했습니다. 단언이 실패한 실행은 거기서 끊기므로, " \
            "그 뒤에 이어졌을 일은 확인하지 못했습니다."
        end
        if @pursuit&.pause && @pursuit.paths.positive?
          happened = kind == :sometimes ? "참이 됐습니다" : "깨졌습니다"
          reasons <<
            if (wavering = @wavering&.[](key))
              "걸음마다 그 앞에 #{with_commas(@pursuit.pause)}마이크로초를 두고 빈 데이터베이스에서 처음부터 한 실제 실행 하나에서는 #{happened}" \
                "(걸음: #{wavering.path.map(&:to_s).join(" → ")}). 하지만 걸음 앞에 두는 시간과 시계가 흐르는 빠르기를 바꿔서 처음부터 다시 실행하니 " \
                "그렇지 않았습니다. 시각의 초 아래 숫자가 어떻게 떨어지느냐에 달린 일이어서, #{kind == :sometimes ? "증거" : "반례"}로 삼지 않습니다."
            elsif shown
              "걸음마다 그 앞에 #{with_commas(@pursuit.pause)}마이크로초를 두고 빈 데이터베이스에서 처음부터 하는 #{pursuit_text}도 해 봤습니다."
            else
              "걸음마다 그 앞에 #{with_commas(@pursuit.pause)}마이크로초를 두고 빈 데이터베이스에서 처음부터 하는 #{pursuit_text}도 해 봤지만, " \
                "거기서도 #{kind == :sometimes ? "참이 되지 않았습니다" : "깨지지 않았습니다"}. 시각들이 얼마나 떨어져 있느냐에 따라 달라지는 세계라서, " \
                "이것으로 증명됐다고 할 수는 없습니다."
            end
        end
        if @pursuit&.manner && @pursuit.paths.positive?
          how, why =
            if @pursuit.manner.first == :apart
              ["걸음마다 그 앞에 #{@pursuit.manner[1]}초를 두고#{"(실행마다 마지막 걸음이 분이 바뀐 직후에 오게 시계를 맞춰서)" if @pursuit.manner[2]}",
                "걸음 사이에 흐르는 시간에 따라 달라지는 세계라서"]
            else
              ["시계를 초의 뒷부분(#{late_text(@pursuit.manner[1])}초 지난 때)에서 시작해서", "초 안의 어디쯤에서 실행되느냐에 따라 달라지는 세계라서"]
            end
          reasons <<
            if shown then "#{how} 빈 데이터베이스에서 처음부터 하는 #{pursuit_text}도 해 봤습니다."
            else
              "#{how} 빈 데이터베이스에서 처음부터 하는 #{pursuit_text}도 해 봤지만, 거기서도 " \
                "#{kind == :sometimes ? "참이 되지 않았습니다" : "깨지지 않았습니다"}. #{why}, 이것으로 증명됐다고 할 수는 없습니다."
            end
        end
        reasons << lucky_text(kind, key) if @lucky&.key?(key)
        reasons << fickle_run_text(kind, key) if @fickle&.key?(key)
        reasons << "탐색을 끝내지 못했습니다." if reasons.empty? && !(@closed && @audited)
        return [:unknown, reasons] unless reasons.empty?

        total = @cut.values.sum
        return [:proved, []] if total.zero?

        [:proved_within_bounds,
          ["범위(#{@cut.keys.map(&:inspect).join(", ")}) 안의 모든 경우를 확인했습니다. 범위 밖으로 나간 실행 #{total}번은 거기서 멈췄고, " \
           "범위 밖 상태에서는 아무것도 확인하지 않았습니다."]]
      end

      # A real execution showed the property broken (or, for "sometimes", true), and
      # so did the run from scratch after it - through numbers both were handed.
      # +again+: the reason has just been given in full (for what the search found).
      def lucky_text(kind, key, again: false)
        finding, luck = @lucky[key]
        steps = finding.path.empty? ? "setup 직후의 시작 상태에서" : "걸음: #{finding.path.map(&:to_s).join(" → ")}"
        seen = "빈 데이터베이스에서 처음부터 한 실제 실행 하나에서#{again ? "도" : "는"} #{kind == :sometimes ? "참이 됐고" : "깨졌고"}(#{steps}), " \
          "새 프로세스에서 처음부터 다시 실행해도 같았습니다."
        return "#{seen} 하지만 #{inherited_text(kind, luck)}" unless again

        "#{seen} 그 실행도 미리 만들어 둔 생성기에서 수를 뽑으므로(#{luck[0]} — #{relative(luck[1])}), 같은 까닭으로 " \
          "#{kind == :sometimes ? "증거" : "반례"}로 삼지 않습니다."
      end

      # A real execution showed the property broken (or, for "sometimes", true) -
      # and the same execution, made again, did not show it every time: not the
      # first time (+runs+ is nil), or not each time after that.
      def fickle_run_text(kind, key)
        finding, runs, drew, timed = @fickle[key]
        steps = finding.path.empty? ? "setup 직후의 시작 상태에서" : "걸음: #{finding.path.map(&:to_s).join(" → ")}"
        if runs
          return "빈 데이터베이스에서 처음부터 한 실제 실행 하나에서는 #{kind == :sometimes ? "참이 됐고" : "깨졌고"}(#{steps}), " \
            "새 프로세스에서 다시 실행했을 때도 같았습니다. 하지만 #{fickle_text(kind, runs, drew, timed)}"
        end

        "빈 데이터베이스에서 처음부터 한 실제 실행 하나에서는 #{kind == :sometimes ? "참이 됐지만" : "깨졌지만"}(#{steps}), 같은 걸음을 새 프로세스에서 " \
          "처음부터 다시 실행했을 때는 그렇지 않았습니다. #{fickle_cause(drew)} 일어나기도 하고 안 일어나기도 하는 일로 보입니다: " \
          "적힌 걸음을 그대로 따라 해도 매번 재현되지는 않으므로 #{kind == :sometimes ? "증거" : "반례"}로 삼지 않습니다.#{fickle_advice(drew)}"
      end

      # Why a run that showed the same thing a second time is not counted: it did
      # not show every time. +runs+: [how often it showed, how often it was made];
      # +drew+: the number the app drew in it, [what, where], if one was heard.
      # +timed+: the generator the app made in it with the time for a seed, if it
      # did - the runs then began a minute apart.
      def fickle_text(kind, runs, drew, timed = nil)
        "그렇게 #{runs[1]}번 실행한 가운데 #{runs[0]}번만 같았습니다. #{fickle_cause(drew, timed)} 일어나기도 하고 안 일어나기도 하는 " \
          "일입니다: 적힌 걸음을 그대로 따라 해도 매번 재현되지는 않으므로 #{kind == :sometimes ? "증거" : "반례"}로 삼지 않습니다.#{fickle_advice(drew)}"
      end

      # What a thing that shows in one run and not in the next hangs on, as far as
      # that can be said. A draw that was heard in the run is not known to be the
      # cause: it is one that may be.
      def fickle_cause(drew, timed = nil)
        if timed
          "그 실행에서 앱은 지금 시각을 씨앗으로 생성기를 만듭니다(#{timed[1]}). 그래서 실행마다 시작 시각을 1분씩 늦췄습니다. 시작한 시각에 따라"
        elsif drew
          "그 실행에서 앱은 무작위로 수를 뽑습니다(#{drew[0]} — #{drew[1]}). 그 수 때문일 수도 있고, Proven에 들리지 않는 다른 것" \
            "(gem이 뽑은 수, 무작위로 만든 id나 토큰과 그 순서, 프로세스 밖에 남아 있는 것) 때문일 수도 있습니다. 어느 쪽이든 실행할 때마다 달라지는 것에 따라"
        else "실행할 때마다 달라지는 것(무작위로 만든 값, 프로세스 밖에 남아 있는 것 등)에 따라"
        end
      end

      def fickle_advice(drew)
        drew ? " 뽑힌 수 때문이라면, 고를 값을 행동의 인자로 받게 하면(예: action :roll, face: 1..6) 어느 값에서 그런지까지 판정합니다." : ""
      end

      # Why a run that showed the same thing twice is not counted. +luck+: the draw
      # it made, [what, where] (see Chance.inherited).
      def inherited_text(kind, luck)
        "그 실행은 앱이 미리 만들어 둔 생성기(부팅할 때, 또는 클래스나 증명 파일이 읽힐 때 만든 것)에서 수를 뽑습니다" \
          "(#{luck[0]} — #{relative(luck[1])}). Proven이 띄우는 프로세스는 모두 한 번의 부팅에서 갈라져 나와 그 생성기를 똑같은 자리에서 " \
          "물려받으므로, 다시 실행해도 같은 수가 나옵니다: 그 수가 뽑혀서 일어난 일인지, 어떤 수가 뽑혀도 일어나는 일인지 Proven은 가를 수 없습니다. " \
          "실제 앱에서는 프로세스마다, 그때까지 몇 번 뽑았느냐에 따라 다른 수가 나오므로 같은 걸음으로 재현된다고 말할 수 없어서, " \
          "#{kind == :sometimes ? "증거" : "반례"}로 삼지 않습니다."
      end

      # What the real executions made after the search stopped add to that.
      # +shown+: one of them did show it, and is not counted (told elsewhere).
      def pursued(kind, shown = false)
        return "" unless @pursuit && @pursuit.paths.positive? && !@pursuit.pause && !@pursuit.manner
        return " 그 뒤 빈 데이터베이스에서 처음부터 하는 #{pursuit_text}를 해 봤습니다(탐색을 끝까지 하려면 --keep-going)." if shown

        " 그 뒤 빈 데이터베이스에서 처음부터 하는 #{pursuit_text}를 해 봤고, 거기서도 #{kind == :sometimes ? "참이 되지 않았습니다" : "깨지지 않았습니다"}. " \
          "같은 순서라도 실행할 때마다 달라질 수 있는 세계라서, 이것으로 증명됐다고 할 수는 없습니다(탐색을 끝까지 하려면 --keep-going)."
      end

      # How far the search got before it stopped, said for one kind of property.
      # What a search that stopped saw was not run a second time, and is said so.
      def reached(kind)
        scope = @cut.empty? ? "" : "범위 안의 "
        once = " 여기까지 본 것도 한 번 실행해 본 결과일 뿐, 다시 실행해 확인(재확인)한 것은 아닙니다."
        if kind == :sometimes
          return "시작 상태에서는 참이 아니었고, 그 뒤는 확인하지 못했습니다." if @complete_depth.zero?

          "탐색에서는 #{scope}#{@complete_depth}걸음 이하의 실행에서 한 번도 참이 되지 않았고, 그보다 긴 실행은 확인하지 못했습니다.#{once}"
        else
          if @complete_depth.zero?
            return "시작 상태에서 나가는 걸음도 다 실행해 보지 못했습니다." if kind == :step

            return "이 성질은 시작 상태에서는 깨지지 않았지만, 그 뒤는 확인하지 못했습니다."
          end

          # (Where the app draws numbers, a step taken once is one of the runs it
          # has from that state - not all of them. So it is where a step comes out
          # otherwise each time it is taken, and where it makes values of random
          # bytes: the search took it with the bytes it drew that once.)
          seen_once =
            if @problems.any? { |problem| problem.kind == :chance } then "수를 뽑는 걸음은 그때 뽑힌 수로 실행한 결과만 봤습니다"
            elsif @definition.tokens then "무작위로 만든 값은 걸음마다 그때 뽑힌 값 하나로만 봤습니다"
            elsif @problems.any? { |problem| problem.kind == :unrepeatable } then "다시 실행하면 달라지는 걸음은 그때의 결과 하나만 봤습니다"
            end
          if seen_once
            return "탐색이 실행해 본 #{scope}#{@complete_depth}걸음 이하의 실행에서는 이 성질이 깨지지 않았지만(#{seen_once}), " \
                   "그보다 긴 실행은 확인하지 못했습니다.#{once}"
          end

          "탐색에서는 이 성질이 #{scope}#{@complete_depth}걸음 이하의 모든 실행에서 깨지지 않았지만, 그보다 긴 실행은 확인하지 못했습니다.#{once}"
        end
      end

      def verdict(kind, property, status, reasons: [], trace: nil, location: nil, suspect: false)
        # (What is said of every case of a world whose random bytes were kept is
        # said on the proof's word that the app makes nothing of them: see Tokens.)
        assumed = @definition.tokens && trace.nil? && status != :unknown
        Verdict.new(
          kind: kind, description: property.description, status: status, reasons: reasons, trace: trace, location: location,
          suspect: suspect, assumptions: assumed ? [:opaque_tokens] : []
        )
      end

      def notes
        notes = []
        @definition.actions.each do |action|
          stats = @action_stats[action.name] || NO_RUNS
          if stats.runs.zero?
            notes <<
              if @closed
                "한 번도 실행되지 않은 행동: #{action.name} (어느 상태에서도 인자로 고를 값이 없었습니다)."
              else
                "한 번도 실행되지 않은 행동: #{action.name} (탐색이 거기까지 가지 못했습니다)."
              end
          elsif stats.changed.zero? && stats.assertions.zero? && @closed
            notes << "한 번도 상태를 바꾸지 못한 행동: #{action.name} (#{stats.runs}번 실행, 단언 없음). 의도한 것인지 확인하세요."
          end
        end
        if @closed && @nodes.size == 1 && @definition.actions.any?
          notes << "이 세계는 시작 상태에서 한 발짝도 움직이지 않았습니다. '증명됨'은 시작 상태 하나에 대한 말일 뿐입니다."
        end
        notes
      end

      # For a search that ran into a limit: the parts of the state that took the most
      # different values, with how many and - for numbers and the clock - from where
      # to where: [part, how many, span or nil]. A world does not come to an end while
      # something in it keeps taking values it has not had before; this is where to
      # look for it. (Times count by their second here, so that the order of times
      # alone does not show up as "ever new".)
      def varied
        return nil if @nodes.size < VARIED_FROM

        seen = Hash.new { |hash, part| hash[part] = {} }
        columns = @database.stores.map { |store| store.tables.to_h { |table| [table.name, table.columns] } }
        @nodes.each do |node|
          node.snapshot.images.each_with_index do |image, index|
            image.tables.each do |table, rows|
              names = columns[index][table] or next
              rows.each do |row|
                names.each_with_index do |name, position|
                  value = row[position + 1]
                  # (A time counts by its second: the digits below it only say how often the clock was read.)
                  seen["#{table} 표의 #{name} 열"][value.is_a?(String) ? Timeline.whole(value) : value] = true
                end
              end
            end
            image.sequences.to_a.each { |_, table, value| seen["#{table} 표의 다음 id"][value] = true }
          end
          # (What the scene holds is told apart by a digest of it, wrapped so that it
          # does not pass for a number of the world below.)
          scene = node.scene
          scene.variables.each do |name, value|
            seen["증명의 변수 #{name}"][[Timeline.of(value).skeleton.hash]] = true unless name == Runtime::SAME
          end
          seen["큐에서 기다리는 작업"][[scene.jobs.map { |job| job.profile.skeleton }.sort.hash]] = true
          seen["브라우저의 쿠키"][[Timeline.of(scene.browser.key).skeleton.hash]] = true if scene.browser
          seen["시계의 초"][Time.at(node.clock[0]).utc.strftime("%Y-%m-%d %H:%M:%S")] = true
        end
        most = seen.select { |_, values| values.size > 1 }.max_by(3) { |_, values| values.size }
        most.map do |part, values|
          # Numbers that only ever grow are what keeps a world open: say how far they
          # got. (So with the clock, whose seconds are written as times.)
          found = values.keys
          span = "#{found.min}~#{found.max}" if found.all?(Integer) || part.start_with?("시계")
          [part, values.size, span]
        end
      end

      # ---- small things ------------------------------------------------------

      def with_commas(number)
        number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
      end

      def relative(path)
        path.to_s.delete_prefix("#{Rails.root}/")
      end

      # A cache key as the report shows it. A file store names the file the entry is
      # kept in: the app's own directory is left out, and of a long key the end is
      # shown - that is where the name the app gave it stands.
      def cache_key(key)
        text = relative(key)
        text.size > 80 ? "…#{text[-79..]}" : text
      end

      # (in words) How a world can be had in which the cache store +store+ (the
      # name of its class) keeps nothing. +rails+: what Rails.cache is here. A
      # store that is not Rails.cache - one the app made for itself - goes on
      # keeping whatever the test environment's cache_store says.
      def without_cache(store, rails)
        return "test 환경의 캐시 저장소가 :null_store이면 확인할 수 있습니다." if rails.nil? || rails.to_s == store.to_s

        "이 저장소는 Rails.cache가 아니라(test 환경의 Rails.cache는 #{rails}입니다) 앱이 따로 만들어 쓰는 캐시 저장소여서, " \
          "config.cache_store를 바꿔도 그대로 남습니다. test 환경에서 앱이 그 저장소에 아무것도 두지 않게 하면 - 앱에 그 캐시를 끄는 설정이 있으면 " \
          "그것으로 - 확인할 수 있습니다."
      end

      def guarded
        yield
      rescue Unsupported, DefinitionError => error
        problem(error.is_a?(Unsupported) ? :unsupported : :definition, error.message)
      end

      def problem(kind, message, path = nil)
        return if @problems.any? { |existing| existing.message == message }

        @problems << Problem.new(kind, message, path)
      end

      def source(block)
        file, line = block.source_location
        root = "#{Rails.root}/"
        "#{file.to_s.delete_prefix(root)}:#{line}"
      end

      def format_seconds(seconds)
        seconds == seconds.round ? seconds.round.to_s : seconds.round(2).to_s
      end

      # (A world in which the app draws numbers is searched until something is
      # found or the time is up - see beyond_chance? - and whoever is waiting is
      # told so while it lasts.)
      def report_progress
        return unless @progress

        drawing = @runtime.unseen[:chance] &&
          "무작위로 수를 뽑는 세계라서 증명은 할 수 없습니다. 깨지는 실행을 찾아 #{format_seconds(@budget[:seconds])}초까지 탐색합니다(--max-seconds)"
        @progress.call(states: @nodes.size, transitions: @transitions.size, seconds: elapsed, note: drawing || nil)
      end

      def elapsed
        now - @started
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
  end
end
