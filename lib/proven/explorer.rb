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
    Node = Struct.new(:id, :snapshot, :clock, :key, :parent, :step, :depth)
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
      @action_stats = Hash.new { |hash, name| hash[name] = Result::ActionStats.new(0, 0, 0, 0, 0, 0) }
      @closed = false
      @stopped = nil
      @complete_depth = 0
      @rechecked = 0
      @audited = false
      @initial_rows = {}
    end

    def run
      @started = now
      Runtime.current = @runtime
      @runtime.watch_jobs do
        guarded { explore }
        guarded { audit } if @closed && @problems.empty?
        note_jobs
        guarded { confirm }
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
      end

      # Once something is found, the developer needs it now, not after the rest of
      # a (possibly much larger, because broken) world has been searched.
      def found_something?
        return false if @keep_going || @candidates.empty?

        @stopped ||= "반례가 나와서 탐색을 멈췄습니다(끝까지 보려면 --keep-going)"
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
        @initial_rows = snapshot.row_counts
        return nil unless within_bounds?(initial: true)

        root = add_node(snapshot, nil, nil)
        inspect_state(root)
        found_something? ? nil : root
      rescue Minitest::Assertion, StandardError => error
        raise if error.is_a?(Proven::Error)

        problem(:setup, "setup이 실패했습니다: #{error.class}: #{error.message}")
        nil
      end

      def build_initial_state
        @runtime.start(@instant)
        [@database.snapshot.key, @clock.reading, @runtime.variables]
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
          key = [snapshot.key, @clock.reading]
          @transitions << Transition.new(node.id, step, outcome, key)

          stats = @action_stats[step.action]
          stats.runs += 1
          stats.assertions += outcome.assertions.to_i
          stats.changed += 1 if key != node.key

          target = @index[key]
          fresh = false
          if target.nil? && !@outside.key?(key)
            case within_bounds?
            when true
              target = add_node(snapshot, node, step)
              queue << target
              fresh = true
            when false
              @outside[key] = true
            else
              return false
            end
          end

          if target.nil?
            stats.cut += 1
            next
          end

          case outcome.kind
          when :failed
            stats.failed += 1
            @candidates[[:action, step.action]] ||= Finding.new(path_to(node) + [step], outcome.message, outcome.location)
          when :raised
            stats.raised += 1
            unless @problems.any? { |existing| existing.kind == :raised }
              problem(:raised,
                "행동 #{step}이(가) 예외로 끝났습니다: #{outcome.error}: #{outcome.message} (#{outcome.location}). " \
                "일어나도 되는 예외라면 행동 블록 안에서 rescue 하세요.",
                path_to(node) + [step])
            end
          end

          inspect_state(target) if fresh
          report_progress
          if found_something?
            @complete_depth = node.depth
            return false
          end
        end
        true
      end

      def list_steps(node)
        @runtime.steps
      rescue Minitest::Assertion, StandardError => error
        raise if error.is_a?(Proven::Error)

        problem(:arguments, "행동의 인자를 나열하다 실패했습니다: #{error.class}: #{error.message}", path_to(node))
        nil
      end

      # Checks the properties in the state the database is in right now.
      def inspect_state(node)
        @definition.of(:always).each do |property|
          next if @candidates.key?(property) || @check_errors.key?(property)

          check = @runtime.check(property)
          case check.status
          when :false then @candidates[property] = Finding.new(path_to(node), check.message, check.location)
          when :error then @check_errors[property] = Finding.new(path_to(node), check.message, check.location)
          end
        end

        @definition.of(:sometimes).each do |property|
          next if @witnesses.key?(property) || @check_errors.key?(property)

          check = @runtime.check(property)
          case check.status
          when :true then @witnesses[property] = Finding.new(path_to(node), nil, nil)
          when :error then @check_errors[property] = Finding.new(path_to(node), check.message, check.location)
          end
        end
      end

      # true, false, or nil when a bound block itself broke.
      def within_bounds?(initial: false)
        @definition.of(:bound).each do |bound|
          check = @runtime.check(bound)
          case check.status
          when :false
            if initial
              problem(:bound, "시작 상태가 이미 범위 #{bound.description.inspect} 밖입니다. 이대로는 확인할 세계가 없습니다.")
              return nil
            end
            @cut[bound.description] += 1
            return false
          when :error
            problem(:bound, "범위 #{bound.description.inspect}: #{check.message} (#{check.location})")
            return nil
          end
        end
        true
      end

      def add_node(snapshot, parent, step)
        clock = @clock.reading
        node = Node.new(@nodes.size, snapshot, clock, [snapshot.key, clock], parent, step, parent ? parent.depth + 1 : 0)
        @nodes << node
        @index[node.key] = node
        node
      end

      def go(node)
        @database.restore(node.snapshot)
        @clock.set(Clock.time_at(node.clock)) unless @clock.reading == node.clock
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
            "시간 한도 #{@budget[:seconds].round}초에 닿았습니다"
          end
        return false unless reason

        @stopped = reason
        @complete_depth = node.depth
        true
      end

      # ---- running everything again ------------------------------------------

      # A proof by exhaustion is only as good as the assumption that running a step
      # in a state always does the same thing. So every step is run a second time,
      # in the opposite order, and must end exactly as it did the first time. State
      # that hides outside the database, or code that depends on chance or on the
      # real clock, shows up here as a difference.
      #
      # A tiny world gives chance too few opportunities to show itself, so it is
      # gone through several times, until at least MINIMUM_RECHECKS steps were re-run.
      def audit
        deadline = @budget[:seconds] * 2
        rounds = @transitions.empty? ? 0 : (MINIMUM_RECHECKS.to_f / @transitions.size).ceil
        rounds.times do |round|
          (round.even? ? @transitions.reverse_each : @transitions.each).each do |transition|
            return if audit_out_of_time?(deadline)

            node = @nodes[transition.from]
            go(node)
            outcome = @runtime.perform(transition.step)
            key = [@database.snapshot.key, @clock.reading]
            @rechecked += 1
            next if outcome.signature == transition.outcome.signature && key == transition.key

            problem(:unrepeatable,
              "같은 상태에서 같은 행동 #{transition.step}을(를) 다시 실행했더니 결과가 달랐습니다. " \
              "실행할 때마다 달라지는 코드(무작위 값, 실제 시각, DB 밖에 남는 상태)가 있으면 모든 경우를 다 봤다고 말할 수 없습니다.",
              path_to(node) + [transition.step])
            return
          end
        end

        @nodes.reverse_each do |node|
          return if audit_out_of_time?(deadline)

          go(node)
          next if @runtime.steps == @steps[node.id]

          problem(:unrepeatable, "같은 상태에서 행동의 인자를 다시 나열했더니 목록이 달랐습니다.", path_to(node))
          return
        end
        @audited = true
      end

      def audit_out_of_time?(deadline)
        return false if elapsed < deadline

        problem(:unrepeatable, "모든 경우를 한 번씩 실행했지만, 시간 한도 안에 두 번째 실행(재확인)을 끝내지 못했습니다.")
        true
      end

      def note_jobs
        return if @runtime.job_count.zero?

        problem(:jobs,
          "행동이 작업(Active Job)을 #{@runtime.job_count}번 큐에 넣었습니다. 큐에 들어간 작업이 나중에 실행되는 경우는 아직 탐색하지 못합니다.")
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
              reproduce(finding) { |steps| steps.last.outcome.kind == :failed ? steps.last.outcome : nil }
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

          @traces[problem] = reproduce(Finding.new(problem.path, nil, nil)) { true }
        end
      end

      def reproduce(finding)
        steps = @runtime.replay(@instant, finding.path)
        evidence = yield steps
        message = evidence.respond_to?(:message) ? evidence.message : finding.message
        location = evidence.respond_to?(:location) ? evidence.location : finding.location
        Verdict::Trace.new(steps, message || finding.message, location || finding.location, evidence ? true : false)
      rescue Minitest::Assertion, StandardError => error
        raise if error.is_a?(Proven::Error)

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
          proof: @proof.name,
          file: @proof.source_file,
          world: Result::World.new(
            @initial_rows,
            @definition.actions.map { |action| [action.name, action.domains.transform_values(&:description)] },
            @definition.of(:bound).map(&:description),
            @instant
          ),
          stats: Result::Stats.new(
            @nodes.size, @transitions.size, @cut.dup, @nodes.map(&:depth).max || 0, @closed, @stopped,
            @complete_depth, @rechecked, @action_stats.dup, elapsed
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

        status, reasons = standing
        verdict(:always, property, status, reasons: reasons, location: location)
      end

      def sometimes_verdict(property)
        location = source(property.block)
        return found(:sometimes, property, property, :proved, location) if @witnesses.key?(property)
        return errored(:sometimes, property, location) if @check_errors.key?(property)

        status, reasons = standing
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

        status, reasons = standing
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

      # What can be said about a property that nothing was found against.
      def standing
        reasons = @problems.map(&:message)
        if @stopped
          reasons << "#{@stopped}. 이 성질은 길이 #{@complete_depth} 이하의 모든 실행에서 깨지지 않았지만, 그보다 긴 실행은 확인하지 못했습니다."
        end
        if reasons.empty? && !(@closed && @audited)
          reasons << "탐색을 끝내지 못했습니다."
        end
        return [:unknown, reasons] unless reasons.empty?

        total = @cut.values.sum
        return [:proved, []] if total.zero?

        [:proved_within_bounds,
          ["범위(#{@cut.keys.map(&:inspect).join(", ")}) 안의 모든 경우를 확인했습니다. 범위 밖으로 나가는 실행 #{total}개는 따라가지 않았고, 범위 밖에서는 아무것도 확인하지 않았습니다."]]
      end

      def verdict(kind, property, status, reasons: [], trace: nil, location: nil)
        Verdict.new(kind: kind, description: property.description, status: status, reasons: reasons, trace: trace, location: location)
      end

      def notes
        notes = []
        @definition.actions.each do |action|
          stats = @action_stats[action.name]
          if stats.runs.zero?
            notes << "행동 #{action.name}은(는) 한 번도 실행되지 않았습니다(인자로 고를 값이 없었습니다)."
          elsif stats.changed.zero? && stats.assertions.zero?
            notes << "행동 #{action.name}은(는) #{stats.runs}번 실행됐지만 한 번도 상태를 바꾸지 못했고 단언도 없습니다. 의도한 것인지 확인하세요."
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
        @problems << Problem.new(kind, message, path)
      end

      def source(block)
        file, line = block.source_location
        root = "#{Rails.root}/"
        "#{file.to_s.delete_prefix(root)}:#{line}"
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
