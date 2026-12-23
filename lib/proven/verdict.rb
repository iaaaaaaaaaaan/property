# frozen_string_literal: true

module Proven
  # What Proven is willing to say about one property.
  #
  #   :proved               every case of the declared world was run, and it held
  #   :proved_within_bounds the same, but only for the part of the world inside the
  #                         declared bounds; outside them nothing is claimed
  #   :refuted              a concrete case breaks it, and that case was reproduced
  #                         from an empty database
  #   :unknown              none of the above could be established
  #
  # There is no way to construct a "proved" verdict except through Explorer, which
  # only does so after the state space closed and the re-run audit agreed.
  class Verdict
    STATUSES = %i[proved proved_within_bounds refuted unknown].freeze

    # One step of a reproduced run: what was done, how it ended, what it changed,
    # and by how many seconds it moved the clock.
    Step = Struct.new(:step, :outcome, :changes, :clock_moved) do
      def text
        step.to_s
      end
    end

    # A run from an empty database that shows a property false (or, for
    # "sometimes", true). +reproduced+ is true only if a second, from-scratch run
    # of the same steps showed the same thing.
    # +pauses+: nil, or - for a run that shows what it shows only when time passes
    # between its steps - the paces it was made at and came out the same:
    # [[microseconds at each reading of the clock, microseconds before each step], ...].
    # +manner+: nil, or the other way in which the run was made and shows what it
    # shows (see Result::Pursuit). +apart+: for a run made in the usual way - did
    # it show the same with a second before each of its steps? (nil: not tried,
    # or not found out - then +slow+ says, in words, what kept the run with a
    # second before each step from being made to its end.)
    # +inherited+: nil, or - for a run that did show the same thing again, and is
    # not counted as reproduced all the same - the draw it made from a generator
    # that every process of Proven's is handed in the same place: [what, where]
    # (see Chance.inherited).
    # +drew+: nil, or the first number the app drew at random in the run: [what,
    # where]. +runs+: for a run that showed the same thing again and would be
    # reported as found - how often it showed it and how often it was made from
    # scratch in all, each time in a process of its own: [20, 20]. It counts as
    # reproduced only if it showed every time (see Explorer#keeps_showing).
    # +tied+: nil, or where in the run a rest ended just as a limit was up
    # ("file:line" - see Clock#ties).
    # +timed+: nil, or the generator the app made in the run with the time it is
    # for a seed: [what, where]. The runs that were made to see whether it shows
    # every time then began a minute apart (see Explorer#keeps_showing).
    # +bound+: nil, or - for a run that shows what it shows only when it begins
    # in the second it began in - that second (see Explorer#rerun).
    Trace = Struct.new(:steps, :message, :location, :reproduced, :pauses, :manner, :apart, :inherited, :drew, :runs, :tied,
                       :timed, :bound, :slow) do
      # The bare steps, as data (see --json): what a script needs to take them
      # again in the app, without Proven.
      def recipe
        steps.map { |shown| shown.step.recipe }
      end
    end

    # +suspect+: the trace shows the property broken (or, for "sometimes", true), and
    # it was reproduced, but the world it happened in is not one to draw from.
    attr_reader :kind, :description, :status, :reasons, :trace, :location, :suspect

    def initialize(kind:, description:, status:, reasons: [], trace: nil, location: nil, suspect: false)
      raise EngineError, "알 수 없는 판정: #{status.inspect}" unless STATUSES.include?(status)

      @kind = kind
      @description = description
      @status = status
      @reasons = reasons
      @trace = trace
      @location = location
      @suspect = suspect
    end

    def proved?
      status == :proved || status == :proved_within_bounds
    end

    def refuted?
      status == :refuted
    end

    def unknown?
      status == :unknown
    end
  end
end
