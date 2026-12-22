# frozen_string_literal: true

module Proven
  # Runs the real app through every case of a proof's world.
  #
  # Starting from the state the setup blocks build, it takes every possible step
  # from every state it reaches (breadth first, so the first counterexample found
  # is a shortest one), until no step leads anywhere new. Only then - and only
  # after everything has been run a second time with the same results - can a
  # property be called proved.
  class Explorer
    # +answers+ holds what every property said in this state: [property, status].
    Node = Struct.new(:id, :snapshot, :clock, :jobs, :key, :parent, :step, :depth, :answers)
    # A state a bound left out. Kept only so that the bound can be asked again.
    Outside = Struct.new(:snapshot, :clock, :jobs, :bound)
    Transition = Struct.new(:from, :step, :outcome, :key)
    Problem = Struct.new(:kind, :message, :path)
    Finding = Struct.new(:path, :message, :location)

    DEFAULT_BUDGET = { states: 20_000, seconds: 300.0 }.freeze
    MINIMUM_RECHECKS = 64

    def initialize(proof, database:, instant:, budget: {}, progress: nil, keep_going: false)
      @keep_going = keep_going
      @proof = proof
      @definition = proof.definition
      @database = database
      @instant = @definition.clock || instant
      @budget = DEFAULT_BUDGET.merge(@definition.budget).merge(budget.compact)
      @progress = progress
      @clock = Clock.new
      @runtime = Runtime.new(proof, database: database, clock: @clock)

      @nodes = []
      @index = {}
      @outside = {}
      @transitions = []
      @steps = {}
      @problems = []
      @candidates = {}
      @witnesses = {}
      @check_errors = {}
      @cut = Hash.new(0)
      @job_classes = []
      @action_stats = Hash.new { |hash, name| hash[name] = Result::ActionStats.new(0, 0, 0, 0, 0, 0) }
      @closed = false
      @stopped = nil
      @complete_depth = 0
      @rechecked = 0
      @rechecked_checks = 0
      @audited = false
      @initial_rows = nil
    end

    def run
      @started = now
      Runtime.current = @runtime
      watchdog = watch_for_stuck_blocks
      # The watchdog may only interrupt a block of the proof (see Runtime#unit),
      # never the engine while it reads or restores the database.
      Thread.handle_interrupt(Stuck => :never) do
        @runtime.watch do
          guarded { explore }
          guarded { audit } if @closed && @problems.empty? && !@runtime.troubled?
          note_unseen
          guarded { confirm }
        end
      ensure
        dismiss(watchdog)
      end
      result
    ensure
      Runtime.current = nil
      @clock.release
    end

    private
      # ---- exploring ---------------------------------------------------------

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
        second = build_initial_state
        unless first == second
          problem(:setup, "setup이 실행할 때마다 다른 상태를 만듭니다(무작위 값이나 실제 시각에 기대고 있지 않은지 확인하세요).")
          return nil
        end

        snapshot = @database.snapshot
        key = state_key(snapshot)
        @initial_rows = snapshot.row_counts
        case (answer = ask_bounds)
        when :inside
          root = add_node(snapshot, key, nil, nil)
          inspect_state(root)
          found_something? ? nil : root
        when nil then nil
        else
          problem(:bound, "시작 상태가 이미 범위 #{answer.description.inspect} 밖입니다. 이대로는 확인할 세계가 없습니다.")
          nil
        end
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if Runtime.passes_through?(error)

        problem(:setup, "setup이 실패했습니다: #{error.class}: #{error.message}")
        nil
      end

      def build_initial_state
        @runtime.start(@instant)
        [state_key(@database.snapshot), @runtime.variables]
      end

      # What makes two states the same state: every row of every table, the id
      # counters, the clock, and the jobs waiting on the queue.
      def state_key(snapshot)
        [snapshot.key, @clock.reading, @runtime.waiting_key]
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

        outside = @outside[key]
        if outside.nil?
          case (answer = ask_bounds)
          when :inside
            target = add_node(snapshot, key, node, step)
            queue << target
            inspect_state(target)
            return true
          when nil then return false
          else outside = @outside[key] = Outside.new(snapshot, key[1], @runtime.waiting.dup, answer)
          end
        end

        # Outside the declared bounds: the run is counted, its end is not judged.
        stats.cut += 1
        @cut[outside.bound.description] += 1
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

      # Asks every property about the state the database is in right now.
      def inspect_state(node)
        @definition.of(:always).each do |property|
          next if @candidates.key?(property) || @check_errors.key?(property)

          check = @runtime.check(property)
          node.answers << [property, check.status]
          case check.status
          when :false then @candidates[property] = Finding.new(path_to(node), check.message, check.location)
          when :error then @check_errors[property] = Finding.new(path_to(node), check.message, check.location)
          end
        end

        @definition.of(:sometimes).each do |property|
          next if @witnesses.key?(property) || @check_errors.key?(property)

          check = @runtime.check(property)
          node.answers << [property, check.status]
          case check.status
          when :true then @witnesses[property] = Finding.new(path_to(node), nil, nil)
          when :error then @check_errors[property] = Finding.new(path_to(node), check.message, check.location)
          end
        end
      end

      # :inside, the bound that leaves the current state out, or nil if a bound
      # gave no answer (which is then a problem).
      def ask_bounds
        @definition.of(:bound).each do |bound|
          check = @runtime.check(bound)
          case check.status
          when :false then return bound
          when :error
            problem(:bound, "범위 #{bound.description.inspect}: #{check.message} (#{check.location})")
            return nil
          end
        end
        :inside
      end

      # +key+ was taken right after the step, before any check block ran.
      def add_node(snapshot, key, parent, step)
        node = Node.new(@nodes.size, snapshot, key[1], @runtime.waiting.dup, key, parent, step, parent ? parent.depth + 1 : 0, [])
        @nodes << node
        @index[node.key] = node
        node
      end

      # Puts the world back into +state+ (a Node or an Outside): rows, clock, queue.
      def go(state)
        @database.restore(state.snapshot)
        @clock.set(Clock.time_at(state.clock)) unless @clock.reading == state.clock
        @runtime.waiting = state.jobs
      end

      def path_to(node)
        steps = []
        while node&.step
          steps.unshift(node.step)
          node = node.parent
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
      # in a state always does the same thing. So every step is run a second time,
      # in the opposite order, and must end exactly as it did the first time; and
      # every check is asked again, and must give the same answer. State that hides
      # outside the database, or code that depends on chance or on the real clock,
      # shows up here as a difference.
      #
      # A tiny world gives chance too few opportunities to show itself, so it is
      # gone through several times, until at least MINIMUM_RECHECKS were done.
      def audit
        deadline = @budget[:seconds] * 2
        @audited = audit_steps(deadline) && audit_listings(deadline) && audit_answers(deadline)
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
              "같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: #{transition.step}. " \
              "실행할 때마다 달라지는 코드(무작위 값, 실제 시각, DB 밖에 남는 상태)가 있으면 모든 경우를 다 봤다고 말할 수 없습니다.",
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
          next if @runtime.steps == @steps[node.id]

          problem(:unrepeatable, "같은 상태에서 행동의 인자를 다시 나열했더니 목록이 달랐습니다.", path_to(node))
          return false
        end
        true
      end

      def audit_answers(deadline)
        bounds = @definition.of(:bound)
        states = @nodes + @outside.values
        each_round = @nodes.sum { |node| bounds.size + node.answers.size } + @outside.size
        rounds = each_round.zero? ? 0 : (MINIMUM_RECHECKS.to_f / each_round).ceil
        rounds.times do |round|
          (round.even? ? states.reverse_each : states.each).each do |state|
            return false if audit_out_of_time?(deadline)

            go(state)
            changed = changed_answer(state, bounds) or next
            problem(:unrepeatable,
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
          bounds.each do |bound|
            @rechecked_checks += 1
            return bound unless @runtime.check(bound).status == :true
          end
          state.answers.each do |property, status|
            @rechecked_checks += 1
            return property unless @runtime.check(property).status == status
          end
          return nil
        end

        bounds.each do |bound|
          @rechecked_checks += 1
          status = @runtime.check(bound).status
          next if status == :true

          return bound.equal?(state.bound) && status == :false ? nil : bound
        end
        state.bound
      end

      def audit_out_of_time?(deadline)
        return false if elapsed < deadline

        problem(:unrepeatable, "모든 경우를 한 번씩 실행했지만, 시간 한도 안에 두 번째 실행(재확인)을 끝내지 못했습니다.")
        true
      end

      # What the run did that cannot be followed. Jobs that never reached Rails'
      # test adapter ran on the spot or went to a real queue. SQL that asked the
      # database for the time or for a random number got an answer Proven does not
      # control.
      def note_unseen
        @runtime.unexplorable_jobs.each_key do |adapter|
          problem(:jobs,
            "탐색하지 못한 작업(Active Job)이 있습니다. 작업을 받은 큐 어댑터: #{adapter}. Proven은 Rails의 test 큐 어댑터가 " \
            "받아 둔 작업만 '나중에 실행되는 걸음'으로 탐색합니다. 그 밖의 어댑터로 간 작업이 나중에 하는 일은 확인하지 못했습니다.")
        end
        @runtime.unseen.each do |kind, sql|
          shown = sql.gsub(/\s+/, " ").strip[0, 160]
          problem(kind,
            case kind
            when :database_clock
              "앱이 데이터베이스에게 지금 시각을 물었습니다(#{shown}). 데이터베이스의 시계는 Proven이 멈춰 둔 시계를 따르지 않고, " \
              "travel로 움직이지도 않습니다. 시각에 따라 달라지는 일을 실제와 다르게 탐색했을 수 있습니다. " \
              "Ruby의 시각(Time.current)을 SQL에 넘기도록 적으면 확인할 수 있습니다."
            when :database_chance
              "앱이 데이터베이스에게 무작위 값을 요청했습니다(#{shown}). 실행할 때마다 달라질 수 있는 결과로는 모든 경우를 다 봤다고 말할 수 없습니다."
            else
              "앱이 연결 하나에만 속한 저장소를 만들었습니다(#{shown}). 임시 테이블과 ATTACH한 데이터베이스의 내용은 Proven이 상태로 보지 못합니다."
            end)
        end
      end

      # ---- reproducing what was found ----------------------------------------

      # Nothing is reported as a counterexample (or as a witness) on the strength of
      # the search alone. Each one is run again from an empty database, step by
      # step, with no state restored behind the app's back.
      def confirm
        @traces = {}
        @candidates.each do |key, finding|
          @traces[key] =
            if key.is_a?(Array)
              reproduce(finding, ending: :failed) { |steps| steps.last.outcome }
            else
              reproduce(finding) { check = @runtime.check(key); check.status == :false ? check : nil }
            end
        end
        @witnesses.each do |property, finding|
          @traces[property] = reproduce(finding) { check = @runtime.check(property); check.status == :true ? check : nil }
        end
        @check_errors.each do |property, finding|
          @traces[[:error, property]] = reproduce(finding) { check = @runtime.check(property); check.status == :error ? check : nil }
        end
        @problems.each do |problem|
          next unless problem.path

          @traces[problem] = reproduce(Finding.new(problem.path, nil, nil), ending: nil) { true }
        end
      end

      # +ending+ is how the last step must end for the run to count as the same run
      # (nil: any way). Every step before it must run to its end, as it did in the search.
      def reproduce(finding, ending: :ok)
        steps = @runtime.replay(@instant, finding.path)
        kinds = steps.map { |step| step.outcome.kind }
        same_run =
          if ending.nil? then kinds.none?(:missing)
          elsif ending == :ok then kinds.all?(:ok)
          else kinds[0...-1].all?(:ok) && kinds.last == ending
          end
        evidence = same_run ? yield(steps) : nil
        message = evidence.respond_to?(:message) ? evidence.message : finding.message
        location = evidence.respond_to?(:location) ? evidence.location : finding.location
        Verdict::Trace.new(steps, message || finding.message, location || finding.location, evidence ? true : false)
      rescue Exception => error # rubocop:disable Lint/RescueException
        raise if Runtime.passes_through?(error)

        Verdict::Trace.new([], "다시 실행하는 중에 실패했습니다: #{error.class}: #{error.message}", nil, false)
      end

      # ---- verdicts ----------------------------------------------------------

      def result
        verdicts = []
        @definition.of(:always).each { |property| verdicts << always_verdict(property) }
        @definition.of(:sometimes).each { |property| verdicts << sometimes_verdict(property) }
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
            @definition.of(:bound).map(&:description),
            @instant,
            @job_classes.dup,
            @scheduled_jobs ? true : false
          ),
          stats: Result::Stats.new(
            @nodes.size, @transitions.size, @cut.dup, @nodes.map(&:depth).max || 0, @closed, @stopped,
            @complete_depth, @rechecked, @action_stats.dup, elapsed, @rechecked_checks, @audited
          ),
          verdicts: verdicts,
          problems: @problems.map { |problem| [problem, @traces && @traces[problem]] },
          notes: notes
        )
      end

      NOT_REPRODUCED = "탐색 중에는 나타났지만, 빈 데이터베이스에서 처음부터 다시 실행하니 재현되지 않았습니다. " \
        "재현되지 않는 것은 반례로 보고하지 않습니다."

      def always_verdict(property)
        location = source(property.block)
        return found(:always, property, property, :refuted, location) if @candidates.key?(property)
        return errored(:always, property, location) if @check_errors.key?(property)

        status, reasons = standing(:always)
        verdict(:always, property, status, reasons: reasons, location: location)
      end

      def sometimes_verdict(property)
        location = source(property.block)
        return found(:sometimes, property, property, :proved, location) if @witnesses.key?(property)
        return errored(:sometimes, property, location) if @check_errors.key?(property)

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
        stats = @action_stats[action.name]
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
        trace = @traces&.[](key)
        if trace&.reproduced
          verdict(kind, property, status, trace: trace, location: location)
        else
          verdict(kind, property, :unknown, trace: trace, reasons: [NOT_REPRODUCED], location: location)
        end
      end

      def errored(kind, property, location)
        error = @check_errors.fetch(property)
        verdict(kind, property, :unknown, reasons: ["#{error.message} (#{error.location})"],
          trace: @traces&.[]([:error, property]), location: location)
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

      def verdict(kind, property, status, reasons: [], trace: nil, location: nil)
        Verdict.new(kind: kind, description: property.description, status: status, reasons: reasons, trace: trace, location: location)
      end

      def notes
        notes = []
        @definition.actions.each do |action|
          stats = @action_stats[action.name]
          if stats.runs.zero?
            notes <<
              if @closed
                "한 번도 실행되지 않은 행동: #{action.name} (어느 상태에서도 인자로 고를 값이 없었습니다)."
              else
                "한 번도 실행되지 않은 행동: #{action.name} (탐색이 거기까지 가지 못했습니다)."
              end
          elsif stats.changed.zero? && stats.assertions.zero?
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
