# frozen_string_literal: true

module Proven
  # Everything one proof's run established, and on what footing.
  class Result
    World = Struct.new(:initial_rows, :actions, :bounds, :clock, :jobs, :scheduled_jobs)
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
      :apart, :apart_runs, :late, :aligned, :waits
    )
    # The search for a real execution (see Explorer#pursue): how many were run, up
    # to which length every one of them was run, and whether there were no more.
    # +pause+: nil, or the microseconds that were let pass before each step.
    # +manner+: nil, or the other way in which they were lived through:
    # [:apart, whole seconds before each step] or [:late, microseconds into the
    # second at which the clock started].
    Pursuit = Struct.new(:paths, :depth, :exhausted, :pause, :manner)
    ActionStats = Struct.new(:runs, :changed, :failed, :raised, :cut, :assertions)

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
