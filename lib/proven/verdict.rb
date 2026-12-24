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
      # (A step that was given a value drawn anew in every run - a token, a
      # random id - says where that value stood in this run: whoever takes the
      # steps again has another value there. See Runtime#step_as_here.)
      def text
        stood = step.respond_to?(:stood) ? step.stood : nil
        return step.to_s if stood.nil? || stood.empty?

        places = stood.map do |name, place|
          "#{place["table"]}##{place["rowid"]}의 #{place["column"]}#{"(#{name})" if stood.size > 1 && step.respond_to?(:action)}"
        end
        if step.respond_to?(:action)
          "#{step}  ← 실행할 때마다 새로 뽑히는 값입니다. 따라 할 때는 그 실행에서 #{places.join(", ")}에 있는 값을 넣습니다"
        else
          # (A job that was given a record has the record's id inside an address:
          # the place is where that id is kept - see Runtime#drawn_places.)
          given = stood.each_value.zip(places).map do |place, where|
            place["record"] ? "#{where}에 id가 적힌 #{place["record"]} 레코드를" : "#{where}에 있는 값을"
          end
          "#{step}  ← 실행할 때마다 새로 뽑히는 값을 받은 작업입니다. 따라 할 때는 그 실행에서 #{given.uniq.join(", ")} 받은 작업을 실행합니다"
        end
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
    #
    # +assumptions+: what the verdict rests on besides what was run - the names of
    # the assumptions the proof makes (:opaque_tokens, see Tokens). Only a verdict
    # about every case has any: a run that was found and made again rests on
    # nothing but itself.
    attr_reader :kind, :description, :status, :reasons, :trace, :location, :suspect, :assumptions

    def initialize(kind:, description:, status:, reasons: [], trace: nil, location: nil, suspect: false, assumptions: [])
      raise EngineError, "알 수 없는 판정: #{status.inspect}" unless STATUSES.include?(status)

      @kind = kind
      @description = description
      @status = status
      @reasons = reasons
      @trace = trace
      @location = location
      @suspect = suspect
      @assumptions = assumptions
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
