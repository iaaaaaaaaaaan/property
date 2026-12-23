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
    Finding = Struct.new(:path, :message, :location)

    DEFAULT_BUDGET = { states: 20_000, seconds: 300.0 }.freeze
    MINIMUM_RECHECKS = 64
    # How many states are each gone through once more by a process that has done
    # nothing else: every state of a world this small, and of a larger one this
    # many and one in FRESH_SHARE of the rest.
    # From how many states on a search that ran into a limit says what varied most.
    VARIED_FROM = 30
    FRESH_STARTS = 24
    FRESH_SHARE = 50
    # Microseconds the clock moves on at each reading in those processes (see fresh_start).
    STRIDE = 3
    # ... in every other one of them, in the walks of audit_paces, and when a
    # finding is run from scratch a second time: about a millisecond, or as much
    # of it as fits (see slow_stride). Two times that shared a millisecond at the
    # usual pace no longer do.
    SLOW = 1009
    # Microseconds the readings of one run may add up to at that pace. (A fraction
    # of a second a proof wrote down itself - travel_to "10:00:00.25" - should stay
    # ahead of the clock at either pace, or Clock#pass would decide differently.)
    REACH = 100_000
    # How many states are walked to once more from scratch at that pace.
    SLOW_WALKS = 6
    # How many of the first steps of each kind the search takes twice on the spot
    # (see rehearse).
    REHEARSALS = 2
    # Problems that mean the world did not run as the real app would: time did not
    # pass as real time does, or a store outside the process handed one run what
    # another had left there. What such a world shows is taken neither as a proof
    # nor as a counterexample.
    # (+rhythm+: something the search found shows at one pace of the clock and not
    # at another. +boot+: the app read the database while it booted.)
    DISTORTED = %i[time_ties database_clock lasting_cache rhythm boot].freeze
    # (A problem of the kind +pace+ - a state that does something else when its
    # times lie further apart - is neither of these nor hidden state: nothing is
    # proved in such a world, but a counterexample that shows at either pace
    # stands, and no real execution would tell more.)
    # Signs that the app keeps state where the search cannot see it (see pursue).
    HIDDEN = %i[unrepeatable cache].freeze
    # Problems after which not even a single run from scratch can be relied on:
    # the world could not be started, or its own bounds do not stay put.
    UNSTARTABLE = %i[setup definition unsupported bound arguments unsteady_bound].freeze
    # How far the search for a real execution goes: no execution longer than
    # +steps+ (or than the longest path the search itself took, if that is longer),
    # and no more than +paths+ of them or +seconds+ in all.
    PURSUIT = { paths: 300, seconds: 60.0, steps: 4 }.freeze
    NO_RUNS = Result::ActionStats.new(0, 0, 0, 0, 0, 0).freeze

    # +boot+: what the app did to the database while it booted, in words, if it did anything.
    def initialize(proof, database:, instant:, budget: {}, progress: nil, keep_going: false, boot: nil)
      @keep_going = keep_going
      @boot = boot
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
      @runtime = Runtime.new(proof, database: database, clock: @clock)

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
      @pace = nil
    end

    def run
      @started = now
      problem(:boot, @boot) if @boot
      absorb(in_child("탐색") { explore_world })
      if @closed && @problems.empty? && !@troubled
        absorb(in_child("재확인") { audit_world })
        audit_fresh_starts if @audited
        audit_paces if @audited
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
        loaded = loading
        guarded { explore }
        note_unseen
        {
          loaded: loaded.call,
          nodes: @nodes, outside: @beyond.values, transitions: @transitions, steps: @steps, problems: @problems,
          candidates: @candidates, witnesses: @witnesses, check_errors: @check_errors, cut: @cut,
          job_classes: @job_classes, scheduled_jobs: @scheduled_jobs, action_stats: {}.merge(@action_stats),
          closed: @closed, stopped: @stopped, complete_depth: @complete_depth, initial_rows: @initial_rows,
          root: @root, troubled: @runtime.troubled?, cache_users: @runtime.cache_users,
          shape_count: @shapes&.size, limited: @limited, clock_peak: @clock.peak
        }
      end

      # The constants the app's autoloaders load from here on, in the order they
      # load them.
      def loading
        names = []
        Rails.autoloaders.each { |loader| loader.on_load { |name, _value, _file| names << name } }
        -> { names.dup.freeze }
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
          @stopped ||= "반례가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going)"
        elsif @problems.any? || @runtime.troubled?
          @stopped ||= "문제가 생겨서 탐색을 멈췄습니다(끝까지 보려면 --keep-going)"
        else
          return false
        end
        true
      end

      def begin_world
        first = build_initial_state
        earlier = @database.snapshot
        around = @runtime.scene
        second = build_initial_state
        unless first == second
          problem(:setup,
            "setup이 실행할 때마다 다른 상태를 만듭니다.#{unlike_states(earlier, @database.snapshot, around, @runtime.scene)} " \
            "무작위 값(SecureRandom, has_secure_token, has_secure_password의 salt)이나 실제 시각에 기대는 값은 setup에서 정해진 값으로 적어 주세요.")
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
        steps = list_steps(node) or return false
        @steps[node.id] = steps

        steps.each do |step|
          return false if out_of_budget?(node)

          go(node)
          outcome = @runtime.perform(step)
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
            return false unless arrive(node, step, snapshot, key, stats, queue)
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
        outcome = @runtime.perform(transition.step, fresh_job_id: true)
        return if outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key

        unrepeatable(node, transition, outcome, left)
      end

      # The step ran to its end; this is where it led. Returns false if exploring
      # must stop.
      def arrive(node, step, snapshot, key, stats, queue)
        return true if @index.key?(key)

        outside = @beyond[key]
        if outside.nil?
          case (answer = ask_bounds)
          when :inside
            target = add_node(snapshot, key, node, step)
            queue << target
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
        else
          "예외로 끝난 행동: #{step} — #{outcome.error}: #{outcome.message}#{where}. " \
            "일어나도 되는 예외라면 행동 블록 안에서 rescue 하세요. 예외로 끊긴 실행이 남긴 상태는 확인하지 않습니다."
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
          troubled: @runtime.troubled?, redrawn: @redrawn }
      end

      def audit
        deadline = @budget[:seconds] * 2
        go(@nodes.first)
        load_like_the_search
        go(@nodes.first)
        @audited = redraw_tokens(deadline) && audit_steps(deadline) && audit_listings(deadline) && audit_answers(deadline) &&
          audit_setup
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
          outcome = @runtime.perform(node.step, fresh_job_id: true)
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
        if @variants && only_tokens_differ?(node, transition)
          problem(:unrepeatable,
            "브라우저의 세션 id·CSRF 토큰만 새로 뽑은 것으로 바꿔서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}.#{differently} " \
            "앱이 세션 id(session.id)나 CSRF 토큰을 어딘가에 적어 두거나, 적어 둔 것과 비교하고 있습니다. Rails가 무작위로 뽑는 이 값들을 " \
            "Proven은 '어느 값이든 상관없는 것'으로 보고 상태를 합치는데, 이 앱에서는 그렇지 않습니다. 그래서 탐색이 본 것을 믿을 수 없습니다.",
            path_to(node) + [transition.step])
        else
          problem(:unrepeatable,
            "같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}.#{differently} " \
            "실행할 때마다 달라지는 코드(무작위 값, 실제 시각)나 DB 밖에 남는 상태(메모이제이션, 클래스 변수, 캐시)가 있으면 " \
            "모든 경우를 다 봤다고 말할 수 없습니다.",
            path_to(node) + [transition.step])
        end
      end

      # With the browser the search itself had, does the step end as it did then?
      def only_tokens_differ?(node, transition)
        return false if @variants[node.id].equal?(node.scene.browser)

        variants = @variants
        @variants = nil
        go(node)
        outcome = @runtime.perform(transition.step, fresh_job_id: true)
        outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key
      ensure
        @variants = variants
      end

      # Last of all, in a process that by now has been through the whole world.
      def audit_setup
        return true if build_initial_state == @root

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
        count = [@nodes.size, FRESH_STARTS].min + ([@nodes.size - FRESH_STARTS, 0].max / FRESH_SHARE)
        slow = slow_stride(@clock_peak)
        spread(@nodes, count).each_with_index do |node, turn|
          if audit_out_of_time?(@budget[:seconds] * 2)
            @audited = false
            break
          end

          stride = turn.odd? && slow ? slow : STRIDE
          found, runs = in_child("재확인") { fresh_start(node, (outgoing[node.id] || []).rotate(turn), stride) }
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

      # The clock of such a process moves on by +stride+ microseconds a reading
      # instead of one. States were told apart by which second a time lies in and by
      # which of two times is the earlier (see Timeline); an app that makes something
      # of the distance between two readings, or of the digits below the second,
      # ends a step differently now. If it does, the visit is made once more at the
      # usual pace, to tell that from state kept in the process.
      def fresh_start(node, transitions, stride)
        before = @problems.size
        runs = 0
        guarded do
          go(node)
          load_like_the_search
          @clock.stride = stride
          runs = visit_afresh(node, transitions)
          if @problems.size > before
            found = @problems.slice!(before..)
            @clock.stride = 1
            visit_afresh(node, transitions)
            if @problems.size == before
              problem(:pace,
                "시계가 한 번 읽을 때마다 흐르는 시간을 1마이크로초에서 #{stride}마이크로초로 바꿨더니 결과가 달라졌습니다. " \
                "#{found.first.message.delete_prefix(FRESH).split(KEPT_IN_PROCESS).first.to_s.strip} #{DISTANCE}",
                found.first.path)
            end
          end
        end
        note_unseen
        [@problems.drop(before), runs]
      end

      # The widest pace at which a run that read the clock +reach+ times at the usual
      # pace stays within REACH: SLOW if that fits. Above 3 it is never a multiple of
      # 2 or of 5: at a pace of 1,000 every reading would fall on a whole
      # millisecond, which is as special as it is rare.
      def slow_stride(reach)
        stride = [SLOW, REACH / (reach + 1)].min
        stride -= 1 while stride > 3 && (stride.even? || (stride % 5).zero?)
        stride = 2 if stride < 2
        stride * (reach + 1) <= Clock::LIMIT ? stride : nil
      end

      # ---- the same states, their times further apart --------------------------

      # A state stands for every state that holds the same times in the same order,
      # and the search kept the one it met first: its times lie a few microseconds
      # apart. To see whether the others would do the same, some states are walked
      # to again from an empty database by a clock that moves on much further at
      # each reading - the same times in the same order, far apart. There every
      # check must answer, and every step must end, as it did in the search.
      def audit_paces
        stride = slow_stride(@clock_peak) or return
        outgoing = @transitions.group_by(&:from)
        spread(@nodes, [@nodes.size, SLOW_WALKS].min).each do |node|
          if audit_out_of_time?(@budget[:seconds] * 2)
            @audited = false
            break
          end

          found, runs = in_child("재확인") { walk_slowly(node, outgoing[node.id] || [], stride) }
          if found.empty?
            @pace = stride
            @walked += 1
            @walked_runs += runs
          else
            found.each { |problem| problem(problem.kind, problem.message, problem.path) }
            @audited = false
            break
          end
        end
      end

      def walk_slowly(node, transitions, stride)
        before = @problems.size
        guarded do
          go(node)
          load_like_the_search
          @clock.stride = stride
          if (differs = walk(node, transitions))
            # At the usual pace too? Then it is not the pace.
            @clock.stride = 1
            paced = walk(node, transitions).nil?
            problem(paced ? :pace : :unrepeatable,
              if paced
                "시계가 한 번 읽을 때마다 #{stride}마이크로초씩 흐르게 하고 빈 데이터베이스에서 이 상태까지 다시 걸어왔더니, " \
                "#{differs.first} #{DISTANCE}"
              else
                "새 프로세스에서 빈 데이터베이스로 이 상태까지 다시 걸어왔더니, #{differs.first} #{KEPT_IN_PROCESS}"
              end,
              differs.last)
          end
        end
        note_unseen
        [@problems.drop(before), path_to(node).size + transitions.size]
      end

      # Walks to +node+ from an empty database and does there what the search did
      # there. Returns nil if all of it went as in the search, or what did not, and
      # where: [text, path]. (The state reached is not compared with the one the
      # search reached: a value drawn from a time - a digest, an ETag - is another
      # value at another pace, and says nothing about what the app does.)
      def walk(node, transitions)
        path = path_to(node)
        @runtime.start(@instant)
        path.each_with_index do |step, position|
          next if @runtime.perform(step).completed?

          return ["걸음 #{step}이(가) 탐색 때와 달리 끝까지 실행되지 않았습니다.", path.first(position + 1)]
        end
        here = Outside.new(@database.snapshot, @clock.reading, @runtime.scene, nil)
        if (changed = changed_answer(node, properties(:bound)))
          return ["확인 블록 #{changed.description.inspect}의 답이 탐색 때와 달랐습니다.", path]
        end

        go(here)
        unless @runtime.steps.map(&:key) == @steps[node.id].map(&:key)
          return ["거기서 할 수 있는 걸음의 목록이 탐색 때와 달랐습니다.", path]
        end

        transitions.each do |transition|
          go(here)
          outcome = @runtime.perform(transition.step, fresh_job_id: true)
          next if outcome.signature == transition.outcome.signature

          return ["걸음 #{transition.step}의 결과가 탐색 때와 달랐습니다.#{unlike(transition, outcome)}", path + [transition.step]]
        end
        nil
      end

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
          outcome = @runtime.perform(transition.step, fresh_job_id: true)
          next if outcome.signature == transition.outcome.signature && state_key(@database.snapshot) == transition.key

          problem(:unrepeatable,
            "#{FRESH}걸음 #{transition.step}의 결과가 탐색 때와 달랐습니다.#{unlike(transition, outcome)} #{KEPT_IN_PROCESS}",
            path_to(node) + [transition.step])
          return taken + 1
        end
        transitions.size
      end

      # What came out differently this time, for the developer who has to find out why.
      # +left+: the world the step led to the first time, if that is not one of
      # the states the search kept.
      def unlike(transition, outcome, left = nil)
        first = transition.outcome
        unless outcome.signature.first(3) == first.signature.first(3)
          return " 탐색 때는 '#{ending(first)}', 이번에는 '#{ending(outcome)}'."
        end
        unless outcome.seen == first.seen
          return " 요청이 받은 응답이 달랐습니다: 탐색 때는 #{answers(first.seen)}, 이번에는 #{answers(outcome.seen)}."
        end
        unless outcome.assertions == first.assertions
          return " 실행된 단언의 수가 달랐습니다: 탐색 때는 #{first.assertions}개, 이번에는 #{outcome.assertions}개."
        end

        left ||= (@arrivals ||= @nodes.to_h { |node| [node.key, node] })[transition.key]
        unlike_states(left&.snapshot, @database.snapshot, left&.scene, @runtime.scene)
      end

      def answers(seen)
        return "(요청 없음)" if seen.nil? || seen.empty?

        seen.map { |status, location| location ? "#{status}(→ #{location})" : status.to_s }.join(", ")
      end

      # +wanted+ and +got+: the scenes that go with the two sets of rows.
      def unlike_states(expected, actual, wanted = nil, got = nil)
        return "" unless expected

        places = @database.difference(expected, actual)
        if wanted && got
          places += @runtime.scene_difference(wanted, got)
          places = ["같은 초 안에 있는 시각들의 앞뒤 순서"] if places.empty?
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
          (round.even? ? @transitions.reverse_each : @transitions.each).each do |transition|
            return false if audit_out_of_time?(deadline)

            node = @nodes[transition.from]
            go(node)
            outcome = @runtime.perform(transition.step, fresh_job_id: true)
            key = state_key(@database.snapshot)
            if outcome.signature == transition.outcome.signature && key == transition.key
              @rechecked += 1
              next
            end

            unrepeatable(node, transition, outcome)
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
        @runtime.unseen.each do |kind, (what, *more)|
          shown = what.to_s.gsub(/\s+/, " ").strip[0, 160]
          problem(kind,
            case kind
            when :database_clock
              "앱이 데이터베이스에게 지금 시각을 물었습니다(#{shown}). 데이터베이스의 시계는 Proven이 멈춰 둔 시계를 따르지 않고, " \
              "travel로 움직이지도 않습니다. 시각에 따라 달라지는 일을 실제와 다르게 탐색했을 수 있습니다. " \
              "Ruby의 시각(Time.current)을 SQL에 넘기도록 적으면 확인할 수 있습니다."
            when :database_chance
              "앱이 데이터베이스에게 무작위 값을 요청했습니다(#{shown}). 실행할 때마다 달라질 수 있는 결과로는 모든 경우를 다 봤다고 말할 수 없습니다."
            when :time_ties
              "시각 열 #{shown}은(는) 초 아래를 여섯 자리(마이크로초)까지 담지 못하게 선언되어 있는데, 그 열의 값이 같은 행이 둘 이상 생겼습니다(#{more[0]}). " \
              "Proven의 시계는 읽을 때마다 1마이크로초씩만 흐르기 때문에, 실제로는 서로 다른 시각에 쓰일 행들이 이 열에서는 같은 시각을 갖습니다. " \
              "어느 쪽이 먼저인지에 기대는 코드를 실제와 다르게 실행했을 수 있어서, 이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. " \
              "행을 쓰는 행동을 travel 1.second로 시작하거나, 열을 datetime(6)으로 바꾸면 확인할 수 있습니다."
            when :cache
              "앱이 캐시에 값을 쓰거나, 캐시에 남아 있던 값을 읽었습니다(#{shown}, 키 #{more[0].to_s[0, 80]}). 캐시의 값은 데이터베이스 밖의 " \
              "상태라서 Proven이 걸음마다 되돌리지 못하고, 언제 채워졌는지에 따라 결과가 달라집니다. " \
              "test 환경의 캐시 저장소가 :null_store이면 확인할 수 있습니다."
            when :lasting_cache
              "앱이 캐시에 값을 쓰거나, 캐시에 남아 있던 값을 읽었습니다(#{shown}, 키 #{more[0].to_s[0, 80]}). 이 캐시 저장소의 값은 " \
              "프로세스가 끝나도 남아서, 한 실행이 남긴 값을 다른 실행이 읽습니다. Proven은 앱의 캐시를 비우지도 되돌리지도 않으므로, " \
              "이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. test 환경의 캐시 저장소가 :null_store이면 확인할 수 있습니다."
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
        trace, problems, reach = in_child("재현") do
          before = @problems.size
          trace = reproduce(finding, ending, expected)
          note_unseen
          [trace, @problems.drop(before), @clock.peak]
        end
        problems.each { |found| problem(found.kind, found.message, found.path) }
        keeps_pace(finding, ending, expected, reach) if ending && trace.reproduced
        trace
      end

      # What the search found has shown again from scratch. Once more, in one more
      # process, with the clock moving on about a millisecond at each reading
      # instead of a microsecond. Something that shows at one pace and not at the
      # other happens or does not happen in the real app depending on how long its
      # steps take: a matter of timing, which is neither a counterexample nor a
      # proof of anything.
      def keeps_pace(finding, ending, expected, reach)
        stride = slow_stride(reach) or return
        return if @problems.any? { |problem| problem.kind == :rhythm }

        again = in_child("재현") do
          @clock.stride = stride
          reproduce(finding, ending, expected).reproduced
        end
        return if again

        problem(:rhythm,
          "탐색이 찾은 실행을 빈 데이터베이스에서 처음부터 다시 실행하니, 시계가 한 번 읽을 때마다 1마이크로초씩 흐를 때는 같은 일이 " \
          "일어났지만 #{stride}마이크로초씩 흐를 때는 일어나지 않았습니다(걸음: #{finding.path.map(&:to_s).join(" → ")}). 실제 앱에서는 걸음들이 " \
          "얼마나 빨리 이어지느냐에 따라 일어나기도 하고 안 일어나기도 한다는 뜻이라, 반례로도 증거로도 삼지 않습니다. 앱이 같은 초 안의 " \
          "두 시각에서 '어느 쪽이 먼저인가' 말고 다른 것(밀리초로 깎은 값, 두 시각 사이의 거리)을 쓰는지 살펴보세요.")
      end

      # +ending+ is how the last step must end for the run to count as the same run
      # (nil: any way). Every step before it must run to its end, as it did in the
      # search. +expected+ is the check that must then answer as it did: [number, status].
      def reproduce(finding, ending, expected)
        steps = @runtime.replay(@instant, finding.path)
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
            check = @runtime.check(@properties[expected[0]]) if inside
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
      def pursue
        return unless hidden_state_suspected?

        @unsettled = unsettled
        @pursuit = Result::Pursuit.new(0, 0, false)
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
          @pursuit.exhausted = !cut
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

          found, onward = in_child("실제 실행") { follow(path, @unsettled) }
          @pursuit.paths += 1
          caught = found.select { |property, finding| @unsettled.include?(property) && adopt(property, finding) }
          @unsettled -= caught.keys
          throw :enough if !@keep_going && caught.keys.any? { |property| violation?(property) }

          visited[key] = onward
        end
      end

      def suspicious_steps
        steps = @problems.filter_map { |problem| problem.path&.last&.key if problem.kind == :unrepeatable }
        steps += (@candidates.to_a + @witnesses.to_a).filter_map { |key, finding| finding.path.last&.key unless @traces[key]&.reproduced }
        (steps + @cache_users).uniq
      end

      def hidden_state_suspected?
        return false if @problems.any? { |problem| DISTORTED.include?(problem.kind) || UNSTARTABLE.include?(problem.kind) }

        @problems.any? { |problem| HIDDEN.include?(problem.kind) } ||
          (@candidates.keys + @witnesses.keys).any? { |key| !@traces[key]&.reproduced }
      end

      # Everything that has no answer yet which a real execution could give.
      def unsettled
        keys = (properties(:always) + properties(:sometimes)).map { |_, number| number }
        keys += @definition.actions.map { |action| [:action, action.name] }
        keys.reject { |key| @traces[key]&.reproduced || @check_errors.key?(key) }
      end

      def violation?(key)
        key.is_a?(Array) || @properties[key].kind == :always
      end

      # Runs +path+ from an empty database. Returns the properties (of +wanted+) that
      # its end settles, each with the finding, and the steps that could come next.
      def follow(path, wanted)
        found = {}
        @runtime.start(@instant)
        last = nil
        path.each_with_index do |step, position|
          last = @runtime.perform(step)
          next if last.completed?
          return [found, []] unless position == path.size - 1 # not the run that was asked for

          key = [:action, step.action] if last.kind == :failed && step.is_a?(Runtime::Step)
          found[key] = Finding.new(path, last.message, last.location) if key && wanted.include?(key)
          return [found, []]
        end
        return [found, []] unless properties(:bound).all? { |bound, _| @runtime.check(bound).status == :true }

        wanted.each do |key|
          next if key.is_a?(Array)

          property = @properties[key]
          check = @runtime.check(property)
          if property.kind == :always
            found[key] = Finding.new(path, check.message, check.location) if check.status == :false
          elsif check.status == :true
            found[key] = Finding.new(path, nil, nil)
          end
        end
        [found, @runtime.steps]
      end

      # A finding from a real execution counts once it has been run from scratch
      # again, like any other. Returns true if it then stands.
      def adopt(key, finding)
        witness = !violation?(key)
        trace = rerun(finding, key.is_a?(Array) ? :failed : :ok, key.is_a?(Array) ? nil : [key, witness ? :true : :false])
        return false unless trace.reproduced

        (witness ? @witnesses : @candidates)[key] = finding
        @traces[key] = trace
        @hunted[key] = true
      end

      def pursuit_text
        return "" unless @pursuit

        reach =
          if @pursuit.exhausted then "이 세계의 실행 전부"
          elsif @pursuit.depth.positive? then "#{@pursuit.depth}걸음 이하는 모두"
          else "한 걸음짜리도 다 보지는 못함"
          end
        "실제 실행 #{@pursuit.paths}개(#{reach})"
      end

      # ---- verdicts ----------------------------------------------------------

      def result
        verdicts = []
        properties(:always).each { |property, number| verdicts << always_verdict(property, number) }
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
            @scheduled_jobs ? true : false
          ),
          stats: Result::Stats.new(
            @nodes.size, @transitions.size, @cut.dup, @nodes.map(&:depth).max || 0, @closed, @stopped,
            @complete_depth, @rechecked, @action_stats.dup, elapsed, @rechecked_checks, @audited, @fresh_starts, @pursuit,
            @fresh_runs, @redrawn, @shape_count, (varied if @limited), @walked, @walked_runs, @pace
          ),
          verdicts: verdicts,
          problems: @problems.each_with_index.map { |problem, position| [problem, @traces[[:problem, position]]] },
          notes: notes
        )
      end

      NOT_REPRODUCED = "탐색 중에는 나타났지만, 새 프로세스에서 빈 데이터베이스로 처음부터 다시 실행하니 재현되지 않았습니다. " \
        "재현되지 않는 것은 반례로 보고하지 않습니다. 다른 경로를 실행하다 프로세스에 남은 것(메모이제이션, 클래스 변수, 전역 변수)이 " \
        "결과를 바꿨을 수 있습니다."

      def always_verdict(property, number)
        location = source(property.block)
        return found(:always, property, number, :refuted, location) if @candidates.key?(number)
        return errored(:always, property, number, location) if @check_errors.key?(number)

        status, reasons = standing(:always)
        verdict(:always, property, status, reasons: reasons, location: location)
      end

      def sometimes_verdict(property, number)
        location = source(property.block)
        return found(:sometimes, property, number, :proved, location) if @witnesses.key?(number)
        return errored(:sometimes, property, number, location) if @check_errors.key?(number)

        status, reasons = standing(:sometimes)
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

        status, reasons = standing(:action)
        verdict(:action, property, status, reasons: reasons, location: location)
      end

      # Something was found during the search. It only counts if the from-scratch
      # run showed it again; otherwise the honest answer is "unknown".
      def found(kind, property, key, status, location)
        trace = @traces[key]
        what = kind == :sometimes ? ["참이 되는 경우", "증거", "참이 되는"] : ["깨지는 경우", "반례", "깨지는"]
        if !trace&.reproduced
          reasons = [NOT_REPRODUCED]
          if @pursuit
            reasons << "그래서 #{pursuit_text}를 각각 새 프로세스에서 빈 데이터베이스로 실행해 봤지만, 이 성질이 #{what[2]} 실행은 찾지 못했습니다."
          end
          verdict(kind, property, :unknown, trace: trace, reasons: reasons, location: location)
        elsif @problems.any? { |problem| DISTORTED.include?(problem.kind) }
          verdict(kind, property, :unknown, trace: trace, location: location, suspect: true, reasons: [
            "#{what[0]}가 나왔고 처음부터 다시 실행해도 같았습니다. 하지만 이 세계는 실제 앱과 다르게 실행됐을 수 있어서" \
            "(아래 '문제' 참고), 그 결과를 #{what[1]}로 삼지 않습니다."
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
      def standing(kind)
        reasons = @problems.map(&:message)
        failed = @candidates.keys.filter_map { |key| key.last if key.is_a?(Array) }
        if @stopped
          reasons << "#{@stopped}. #{reached(kind)}"
        elsif failed.any?
          # A failed assertion ends its block on the spot. Whatever the rest of the
          # block would have done, and every state after that, was never seen.
          reasons << "행동 #{failed.join(", ")} 안의 단언이 실패했습니다. 단언이 실패한 실행은 거기서 끊기므로, " \
            "그 뒤에 이어졌을 일은 확인하지 못했습니다."
        end
        reasons << "탐색을 끝내지 못했습니다." if reasons.empty? && !(@closed && @audited)
        return [:unknown, reasons] unless reasons.empty?

        total = @cut.values.sum
        return [:proved, []] if total.zero?

        [:proved_within_bounds,
          ["범위(#{@cut.keys.map(&:inspect).join(", ")}) 안의 모든 경우를 확인했습니다. 범위 밖으로 나간 실행 #{total}번은 거기서 멈췄고, " \
           "범위 밖 상태에서는 아무것도 확인하지 않았습니다."]]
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
          return "이 성질은 시작 상태에서는 깨지지 않았지만, 그 뒤는 확인하지 못했습니다." if @complete_depth.zero?

          "탐색에서는 이 성질이 #{scope}#{@complete_depth}걸음 이하의 모든 실행에서 깨지지 않았지만, 그보다 긴 실행은 확인하지 못했습니다.#{once}"
        end
      end

      def verdict(kind, property, status, reasons: [], trace: nil, location: nil, suspect: false)
        Verdict.new(
          kind: kind, description: property.description, status: status, reasons: reasons, trace: trace, location: location,
          suspect: suspect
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
      # different values, with how many. A world does not come to an end while
      # something in it keeps taking values it has not had before; this is where to
      # look for it. (Times count by their second here, so that the order of times
      # alone does not show up as "ever new".)
      def varied
        return nil if @nodes.size < VARIED_FROM

        seen = Hash.new { |hash, part| hash[part] = {} }
        @nodes.each do |node|
          node.snapshot.images.each do |image|
            image.profiles.each { |table, profile| seen["#{table} 표의 내용"][profile.skeleton.hash] = true }
            image.sequences.to_a.each { |_, table, value| seen["#{table} 표의 다음 id"][value] = true }
          end
          scene = node.scene
          scene.variables.each { |name, value| seen["증명의 변수 #{name}"][Timeline.of(value).skeleton.hash] = true }
          seen["큐에서 기다리는 작업"][scene.jobs.map { |job| job.profile.skeleton }.sort.hash] = true
          seen["브라우저의 쿠키"][Timeline.of(scene.browser.key).skeleton.hash] = true if scene.browser
          seen["시계(몇 초인가)"][node.clock[0]] = true
        end
        seen.map { |part, values| [part, values.size] }.select { |_, count| count > 1 }.max_by(3) { |_, count| count }
      end

      # ---- small things ------------------------------------------------------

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

      def report_progress
        return unless @progress

        @progress.call(states: @nodes.size, transitions: @transitions.size, seconds: elapsed)
      end

      def elapsed
        now - @started
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
  end
end
