# frozen_string_literal: true

module Proven
  # Everything one proof's run established, and on what footing.
  class Result
    # +tokens+: the proof says opaque_tokens (see Tokens).
    # +stamped_ids+: the app made an id that carries the time it was made at
    # (uuid_v7; see Clock#at_clock_gettime).
    World = Struct.new(:initial_rows, :actions, :bounds, :clock, :jobs, :scheduled_jobs, :tokens, :stamped_ids)
    Stats = Struct.new(
      :states, :transitions, :cut, :longest_path, :closed, :stopped, :complete_depth,
      :rechecked, :actions, :seconds, :rechecked_checks, :audited, :fresh_starts, :pursuit, :fresh_runs, :redrawn,
      # +shapes+: how many states there are when states that differ only in the order
      # of their times count as one. +varied+: see Explorer#varied. +walked+: how
      # many states were walked to again with the clock moving on +pace+
      # microseconds at each reading and +gap+ microseconds before each step, and
      # how many steps that took (+walked_runs+).
      :shapes, :varied, :walked, :walked_runs, :pace, :gap,
      # +unloaded+: how many executions were made once more by a process that had
      # loaded nothing ahead, in how many such processes (+unloaded_groups+), and
      # how many of them were then made as the end of a real execution (+load_walks+).
      :unloaded, :unloaded_groups, :load_walks,
      # +stood_in+: on a walk at the slow pace, at most this many digests held by
      # the proof's variables were other digests than in the search, each standing
      # in for one of them (see Explorer#walk).
      :stood_in,
      # +apart+: how many states were walked to again with a whole second passing
      # before each step, and how many steps that took (+apart_runs+); +late+: how
      # many with the clock started late in its second.
      # +aligned+: those walks began at such times that the steps taken from
      # each state came right after a whole minute had begun.
      # +waits+: nil, or the names of the actions that only let one second pass
      # and can be taken at will: with them in the world, no walk was made with a
      # second before each step (see Explorer#waits_at_will).
      :apart, :apart_runs, :late, :aligned, :waits,
      # +anew+: nil, or - for a proof that says opaque_tokens - what going through
      # the world with random bytes drawn anew came to: how many states were made
      # again, how many steps were taken, and how many values stood for one of
      # the search's - each time: it was gone through +passes+ times - how often
      # bytes were drawn again to turn their order round, in how many states that
      # was not brought about the first time, and how many pairs of values were
      # never seen the other way round (see Explorer#audit_tokens): { passes:,
      # states:, runs:, values:, redrawn:, unturned:, owed: }.
      :anew,
      # +levels+: nil, or - for a search that ran into a limit - how many new
      # states each number of steps led to, from none on: [1, 3, 9, ...]. Those up
      # to +complete_depth+ steps are final.
      :levels,
      # +stamped+: nil, or - for a world that makes ids which carry the time they
      # were made at - what going through it again with those ids told the
      # clock's time came to (see Explorer#audit_stamps), for each time it was
      # gone through: [{ states:, runs:, stride:, gap:, wait: }, ...] - the pace
      # the clock kept, and the whole seconds that passed before each step.
      :stamped
    )
    # The search for a real execution (see Explorer#pursue): how many were run, up
    # to which length every one of them was run, and whether there were no more.
    # +pause+: nil, or the microseconds that were let pass before each step.
    # +manner+: nil, or the other way in which they were lived through:
    # [:apart, whole seconds before each step] or [:late, microseconds into the
    # second at which the clock started].
    # +broken+: how many of them did not go the way that was asked for - a step
    # before the last ended otherwise than it had in the execution it follows on
    # from, or a step could not be taken at all, or was not one this execution
    # had to choose from (see Explorer#follow). With one of those, not every
    # order has been lived through, however many were tried.
    Pursuit = Struct.new(:paths, :depth, :exhausted, :pause, :manner, :broken)
    ActionStats = Struct.new(:runs, :changed, :failed, :raised, :cut, :assertions)

    # How far real executions got when some of them did not go as asked (see
    # Pursuit#broken): said in a verdict and in the report alike.
    def self.broken_text(count)
      "그 가운데 #{count}개는 적힌 순서대로 가지 못함: 앞선 걸음이 지난번과 다르게 끝났거나, 그 실행이 온 세계가 다음 걸음을 내놓지 " \
        "않았습니다(걸음의 인자를 고르는 모델·스코프·블록이 그 세계에서는 그 값을 고르지 않음: 프로세스에 남는 상태나 뽑힌 수에 따라 달리 " \
        "끝나는 걸음, 무작위로 만든 값의 크기 순서로 고르는 인자). 그래서 모든 순서를 실행해 본 것은 아닙니다"
    end

    attr_reader :proof, :file, :world, :stats, :verdicts, :problems, :notes

    def initialize(proof:, file:, world:, stats:, verdicts:, problems:, notes:)
      @proof = proof
      @file = file
      @world = world
      @stats = stats
      @verdicts = verdicts
      @problems = problems
      @notes = notes
    end

    def refuted?
      verdicts.any?(&:refuted?)
    end

    # Anything short of a clean answer for everything that was asked.
    def unknown?
      verdicts.any?(&:unknown?) || verdicts.empty? || problems.any?
    end
  end
end
