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
    # How many steps are each taken once more by a process that has done nothing else.
    FRESH_STARTS = 12
    # Problems that mean the world did not run as the real app would: time did not
    # pass as real time does, or a store outside the process handed one run what
    # another had left there. What such a world shows is taken neither as a proof
    # nor as a counterexample.
    DISTORTED = %i[time_ties database_clock lasting_cache].freeze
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

    def initialize(proof, database:, instant:, budget: {}, progress: nil, keep_going: false)
      @keep_going = keep_going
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
      @audited = false
      @initial_rows = nil
      @troubled = false
      @traces = {}
      @pursuit = nil
      @hunted = {}
      @cache_users = []
    end

    def run
      @started = now
      absorb(in_child("탐색") { explore_world })
      if @closed && @problems.empty? && !@troubled
        absorb(in_child("재확인") { audit_world })
        audit_fresh_starts if @audited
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
        guarded { explore }
        note_unseen
        {
          nodes: @nodes, outside: @beyond.values, transitions: @transitions, steps: @steps, problems: @problems,
          candidates: @candidates, witnesses: @witnesses, check_errors: @check_errors, cut: @cut,
          job_classes: @job_classes, scheduled_jobs: @scheduled_jobs, action_stats: {}.merge(@action_stats),
          closed: @closed, stopped: @stopped, complete_depth: @complete_depth, initial_rows: @initial_rows,
          root: @root, troubled: @runtime.troubled?, cache_users: @runtime.cache_users
        }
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
        second = build_initial_state
        unless first == second
          problem(:setup,
            "setup이 실행할 때마다 다른 상태를 만듭니다.#{unlike_states(earlier, @database.snapshot)} " \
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
        problem(:setup, "setup이 실패했습니다: #{error.class}: #{error.message}")
        nil
      end

      def build_initial_state
        @runtime.start(@instant)
        state_key(@database.snapshot)
      end

      # What makes two states the same state: every row of every table, the id
      # counters, the clock, and the scene (the jobs waiting on the queue, the
      # proof's own variables, its browser, the locale and time zone in force).
      def state_key(snapshot)
        [snapshot.key, @clock.reading, @runtime.scene_key]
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
          @transitions << Transition.new(node.id, step, outcome, key)
          note_job(step)

          stats = @action_stats[step.label]
          stats.runs += 1
          stats.assertions += outcome.assertions.to_i
          stats.changed += 1 if key != node.key

          if outcome.completed?
            return false unless arrive(node, step, snapshot, key, stats, queue)
          else
            cut_short(node, step, outcome, stats)
          end

          report_progress
          if found_something?
            @complete_depth = node.depth
            return false
          end
        end
        true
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
          else outside = @beyond[key] = Outside.new(snapshot, key[1], @runtime.scene, answer)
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
        node = Node.new(@nodes.size, snapshot, key[1], @runtime.scene, key, parent&.id, step, parent ? parent.depth + 1 : 0, [])
        @nodes << node
        @index[node.key] = node
        node
      end

      # Puts the world back into +state+ (a Node or an Outside): rows, clock, scene.
      def go(state)
        @database.restore(state.snapshot)
        @clock.set(Clock.time_at(state.clock)) unless @clock.reading == state.clock
        @runtime.scene = state.scene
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
          troubled: @runtime.troubled? }
      end

      def audit
        deadline = @budget[:seconds] * 2
        @audited = audit_steps(deadline) && audit_listings(deadline) && audit_answers(deadline) && audit_setup
      end

      # Last of all, in a process that by now has been through the whole world.
      def audit_setup
        return true if build_initial_state == @root

        problem(:unrepeatable,
          "다른 프로세스에서 setup을 다시 실행했더니 시작 상태가 처음과 달랐습니다.#{unlike_states(@nodes.first&.snapshot, @database.snapshot)} " \
          "실행할 때마다 달라지는 코드나 DB 밖에 남는 상태가 있으면 모든 경우를 다 봤다고 말할 수 없습니다.")
        false
      end

      # The second run still has a single history. So a handful of steps, spread over
      # the world, are each taken once more by a process that has done nothing else:
      # as if the app had just been started in that state.
      def audit_fresh_starts
        spread(@transitions, FRESH_STARTS).each do |transition|
          found = in_child("재확인") { fresh_start(transition) }
          if found.empty?
            @fresh_starts += 1
          else
            found.each { |problem| problem(problem.kind, problem.message, problem.path) }
            @audited = false
            break
          end
        end
      end

      def fresh_start(transition)
        before = @problems.size
        guarded do
          node = @nodes[transition.from]
          go(node)
          changed = changed_answer(node, properties(:bound))
          go(node)
          outcome = @runtime.perform(transition.step, fresh_job_id: true) unless changed
          if changed || outcome.signature != transition.outcome.signature || state_key(@database.snapshot) != transition.key
            problem(changed&.kind == :bound ? :unsteady_bound : :unrepeatable,
              "아무것도 실행하지 않은 새 프로세스를 이 상태에서 시작했더니, " \
              "#{changed ? "확인 블록 #{changed.description.inspect}의 답이" : "걸음 #{transition.step}의 결과가"} 탐색 때와 달랐습니다." \
              "#{unlike(transition, outcome) unless changed} " \
              "프로세스 안에 남는 상태(메모이제이션, 클래스 변수, 전역 설정)에 따라 앱이 다르게 동작합니다. " \
              "setup이 DB 밖의 것(ENV, 설정, 클래스 변수)을 바꾸고 있다면 증명 파일의 최상위에서 바꾸세요.",
              path_to(node) + (changed ? [] : [transition.step]))
          end
        end
        note_unseen
        @problems.drop(before)
      end

      # What came out differently this time, for the developer who has to find out why.
      def unlike(transition, outcome)
        unless outcome.signature == transition.outcome.signature
          return " 탐색 때는 '#{ending(transition.outcome)}', 이번에는 '#{ending(outcome)}'."
        end

        @arrivals ||= @nodes.to_h { |node| [node.key, node] }
        unlike_states(@arrivals[transition.key]&.snapshot, @database.snapshot)
      end

      def unlike_states(expected, actual)
        return "" unless expected

        places = @database.difference(expected, actual)
        places = ["데이터베이스 밖(큐에서 기다리는 작업, 증명의 변수, 쿠키)"] if places.empty?
        " 달랐던 곳: #{places.join(", ")}."
      end

      def ending(outcome)
        case outcome.kind
        when :ok then "끝까지 실행됨"
        when :failed then "단언 실패: #{outcome.message.to_s.lines.first.to_s.strip[0, 80]}"
        when :raised then "예외 #{outcome.error}"
        else "실행할 수 없음"
        end
      end

      # Up to +count+ of the transitions, some of every kind of step, and of each
      # kind the ones taken latest first (those start furthest from the beginning).
      def spread(transitions, count)
        groups = transitions.group_by { |transition| transition.step.label }.values
        return [] if groups.empty?

        each = [count / groups.size, 1].max
        groups.flat_map do |group|
          wanted = [each, group.size].min
          Array.new(wanted) { |position| group[group.size - 1 - (wanted == 1 ? 0 : position * (group.size - 1) / (wanted - 1))] }.uniq
        end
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

            problem(:unrepeatable,
              "같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}.#{unlike(transition, outcome)} " \
              "실행할 때마다 달라지는 코드(무작위 값, 실제 시각)나 DB 밖에 남는 상태(메모이제이션, 클래스 변수, 캐시)가 있으면 " \
              "모든 경우를 다 봤다고 말할 수 없습니다.",
              path_to(node) + [transition.step])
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
              (if more[1]
                "앱이 시각 열 #{more[0]}(으)로 정렬했는데(#{shown}), 그 열의 값이 같은 행이 여럿 있었습니다(#{more[1]}). "
              else
                "앱이 시각 열 #{more[0]}(으)로 정렬한 뒤(#{shown}), 같은 블록에서 그 표의 행을 고치거나 지우거나 되돌렸습니다. " \
                "정렬하던 순간에 시각이 같은 행이 있었는지 Proven이 볼 수 없습니다. "
              end) +
              "시각이 같은 행들 사이의 순서는 데이터베이스가 정해 주지 않습니다. 그리고 Proven의 시계는 멈춰 있어서, 실제로는 " \
              "서로 다른 시각에 만들어질 행들이 여기서는 같은 시각을 갖습니다. 이런 세계에서 나온 결과는 증명으로도 반례로도 삼지 않습니다. " \
              "시각으로 순서를 정하는 코드를 확인하려면 setup에서 시각을 서로 다르게 주고(예: 행을 만드는 사이에 travel 1.minute), " \
              "행을 만드는 행동도 travel로 시작하세요."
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
        trace, problems = in_child("재현") do
          before = @problems.size
          trace = reproduce(finding, ending, expected)
          note_unseen
          [trace, @problems.drop(before)]
        end
        problems.each { |found| problem(found.kind, found.message, found.path) }
        trace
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
            @complete_depth, @rechecked, @action_stats.dup, elapsed, @rechecked_checks, @audited, @fresh_starts, @pursuit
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
            "이 #{what[1]}는 탐색이 아니라 실제 실행에서 찾았습니다. 이 세계에서는 같은 상태에서 같은 걸음을 실행해도 결과가 한결같지 않아서" \
            "(데이터베이스 밖, 프로세스 안에 남는 상태가 있는 것으로 보입니다) 탐색이 본 것을 믿을 수 없었습니다. " \
            "그래서 실제 실행을 짧은 것부터 하나씩, 각각 새 프로세스에서 빈 데이터베이스로 실행했습니다."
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
      def reached(kind)
        scope = @cut.empty? ? "" : "범위 안의 "
        if kind == :sometimes
          return "시작 상태에서는 참이 아니었고, 그 뒤는 확인하지 못했습니다." if @complete_depth.zero?

          "#{scope}#{@complete_depth}걸음 이하의 실행에서는 한 번도 참이 되지 않았고, 그보다 긴 실행은 확인하지 못했습니다."
        else
          return "이 성질은 시작 상태에서는 깨지지 않았지만, 그 뒤는 확인하지 못했습니다." if @complete_depth.zero?

          "이 성질은 #{scope}#{@complete_depth}걸음 이하의 모든 실행에서 깨지지 않았지만, 그보다 긴 실행은 확인하지 못했습니다."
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
