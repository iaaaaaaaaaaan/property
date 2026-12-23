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
      # microseconds at each reading, and how many steps that took (+walked_runs+).
      :shapes, :varied, :walked, :walked_runs, :pace
    )
    # The search for a real execution (see Explorer#pursue): how many were run, up
    # to which length every one of them was run, and whether there were no more.
    Pursuit = Struct.new(:paths, :depth, :exhausted)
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
