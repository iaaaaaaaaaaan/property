# frozen_string_literal: true

require "json"

module Proven
  # Turns results into words. Every verdict is printed together with the world it
  # is about, because "proved" means nothing without saying what was covered.
  class Report
    LABELS = {
      proved: "증명됨",
      proved_within_bounds: "범위 안에서 증명됨",
      refuted: "반례",
      unknown: "모름"
    }.freeze
    MARKS = { proved: "✔", proved_within_bounds: "✔", refuted: "✘", unknown: "?" }.freeze
    COLORS = { proved: 32, proved_within_bounds: 32, refuted: 31, unknown: 33 }.freeze

    def initialize(results, color: false)
      @results = results
      @color = color
    end

    def text
      lines = []
      @results.each do |result|
        lines.concat(result_lines(result))
        lines << ""
      end
      lines << summary_line
      lines << unverified_rails unless Proven.verified_rails?
      lines.join("\n")
    end

    def summary
      counts = Hash.new(0)
      @results.each { |result| result.verdicts.each { |verdict| counts[verdict.status] += 1 } }
      counts
    end

    def json
      JSON.pretty_generate(
        "proven" => VERSION,
        "rails" => Rails.version,
        "rails_verified" => Proven.verified_rails?,
        "summary" => summary.transform_keys(&:to_s),
        "proofs" => @results.map { |result| result_hash(result) }
      )
    end

    private
      def unverified_rails
        "#{paint("주의", 33)}  Proven은 Rails #{VERIFIED_RAILS.join(", ")}의 실제 앱으로 검증했습니다. " \
          "지금의 Rails #{Rails.version}에서는 검증한 적이 없습니다."
      end

      def result_lines(result)
        lines = []
        lines << bold("#{result.proof}  #{dim(relative(result.file))}")
        lines.concat(world_lines(result))
        lines.concat(search_lines(result))
        lines << ""
        result.verdicts.each { |verdict| lines.concat(verdict_lines(verdict)) }
        if result.verdicts.empty?
          lines << "  #{paint("? 모름", 33)}  확인할 성질이 하나도 없습니다(always, sometimes, 또는 행동 안의 단언)."
        end
        result.problems.each { |problem, trace| lines.concat(problem_lines(problem, trace)) }
        result.notes.each { |note| lines << "  #{paint("주의", 33)}  #{note}" }
        lines
      end

      def world_lines(result)
        world = result.world
        rows = world.initial_rows.map { |table, count| "#{table} #{count}행" }.join(", ")
        lines = ["  세계   시작: #{rows.empty? ? "빈 데이터베이스" : rows}"]
        world.actions.each_with_index do |(name, arguments), index|
          shown = arguments.map { |argument, description| "#{argument}: #{description}" }.join(", ")
          lines << "         #{index.zero? ? "행동:" : "     "} #{name}(#{shown})"
        end
        lines << "         행동: 없음" if world.actions.empty?
        world.bounds.each { |bound| lines << "         범위: #{bound.inspect}인 상태만" }
        lines << "         시계: #{world.clock.utc.strftime("%Y-%m-%d %H:%M:%S UTC")}에 멈춰 있음"
        lines
      end

      def search_lines(result)
        stats = result.stats
        ending =
          if stats.closed
            "더 갈 곳이 없을 때까지 모두 실행함"
          elsif stats.stopped
            "중간에 멈춤(#{stats.stopped})"
          else
            "끝내지 못함"
          end
        lines = ["  탐색   상태 #{number(stats.states)}개, 실행 #{number(stats.transitions)}번, 가장 긴 경로 #{stats.longest_path}걸음. #{ending}"]
        stats.cut.each do |bound, count|
          lines << "         범위 #{bound.inspect} 밖으로 나가는 실행 #{number(count)}번은 따라가지 않음 → 범위 밖에서는 아무것도 확인하지 않았습니다"
        end
        if stats.rechecked.positive?
          lines << "         재확인: 모든 실행을 다른 순서로 다시 → #{number(stats.rechecked)}번 모두 처음과 같은 결과"
        end
        lines << "         걸린 시간 #{format("%.1f", stats.seconds)}초"
        lines
      end

      def verdict_lines(verdict)
        label = "#{MARKS[verdict.status]} #{LABELS[verdict.status]}"
        prefix = verdict.kind == :sometimes ? "(일어날 수 있다) " : ""
        lines = ["  #{paint(label, COLORS[verdict.status])}  #{prefix}#{verdict.description}  #{dim(verdict.location)}"]
        if verdict.kind == :sometimes && verdict.status == :refuted
          lines[0] = "  #{paint("✘ 거짓", 31)}  #{prefix}#{verdict.description}  #{dim(verdict.location)}"
        end
        # A bounded proof's limits are spelled out once, in the search summary above.
        verdict.reasons.each { |reason| lines << "      #{reason}" } unless verdict.status == :proved_within_bounds
        lines.concat(trace_lines(verdict)) if verdict.trace
        lines
      end

      def trace_lines(verdict)
        trace = verdict.trace
        lines = []
        if trace.reproduced
          lines << "      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:"
        elsif trace.steps.any?
          lines << "      다시 실행한 과정(재현되지 않음):"
        end
        lines << "        (setup 직후의 시작 상태)" if trace.steps.empty? && trace.reproduced
        trace.steps.each_with_index do |step, index|
          lines << "        #{index + 1}. #{step.text}#{outcome_text(step.outcome)}"
          step.changes.each { |change| lines << "             #{change_text(change)}" }
          lines << "             (바뀐 것 없음)" if step.changes.empty?
        end
        if trace.reproduced && trace.message && verdict.kind != :sometimes
          lines << "      여기서 깨짐: #{trace.message.to_s.strip.gsub("\n", "\n        ")}#{trace.location ? "  (#{trace.location})" : ""}"
        elsif trace.reproduced && verdict.kind == :sometimes
          lines << "      이 상태에서 참이 됩니다."
        end
        lines
      end

      def problem_lines(problem, trace)
        lines = ["  #{paint("문제", 33)}  #{problem.message}"]
        if trace && trace.steps.any?
          lines << "      이렇게 하면 다시 볼 수 있습니다:"
          trace.steps.each_with_index do |step, index|
            lines << "        #{index + 1}. #{step.text}#{outcome_text(step.outcome)}"
          end
        end
        lines
      end

      def outcome_text(outcome)
        case outcome.kind
        when :failed then "  → 단언 실패"
        when :raised then "  → 예외 #{outcome.error}"
        else ""
        end
      end

      def change_text(change)
        row = "#{change.table}##{change.id}"
        case change.kind
        when :insert then "+ #{row}  #{change.details.map { |column, value| "#{column}: #{value.inspect}" }.join(", ")}"
        when :delete then "- #{row}  #{change.details.map { |column, value| "#{column}: #{value.inspect}" }.join(", ")}"
        else "#{row}  #{change.details.map { |column, (from, to)| "#{column}: #{from.inspect} → #{to.inspect}" }.join(", ")}"
        end
      end

      def summary_line
        counts = summary
        parts = [
          "증명됨 #{counts[:proved]}",
          "범위 안에서 증명됨 #{counts[:proved_within_bounds]}",
          "반례 #{counts[:refuted]}",
          "모름 #{counts[:unknown]}"
        ]
        bold("요약: #{parts.join(", ")}")
      end

      def result_hash(result)
        stats = result.stats
        {
          "proof" => result.proof,
          "file" => relative(result.file),
          "world" => {
            "initial_rows" => result.world.initial_rows,
            "actions" => result.world.actions.map { |name, arguments| { "name" => name.to_s, "arguments" => arguments.transform_keys(&:to_s) } },
            "bounds" => result.world.bounds,
            "clock" => result.world.clock.utc.iso8601
          },
          "search" => {
            "states" => stats.states,
            "transitions" => stats.transitions,
            "longest_path" => stats.longest_path,
            "closed" => stats.closed,
            "stopped" => stats.stopped,
            "complete_depth" => stats.complete_depth,
            "cut" => stats.cut,
            "rechecked" => stats.rechecked,
            "seconds" => stats.seconds.round(3),
            "actions" => stats.actions.to_h { |name, action| [name.to_s, action.to_h.transform_keys(&:to_s)] }
          },
          "verdicts" => result.verdicts.map { |verdict| verdict_hash(verdict) },
          "problems" => result.problems.map { |problem, trace| { "kind" => problem.kind.to_s, "message" => problem.message, "trace" => trace && trace_hash(trace) } },
          "notes" => result.notes
        }
      end

      def verdict_hash(verdict)
        {
          "kind" => verdict.kind.to_s,
          "description" => verdict.description,
          "status" => verdict.status.to_s,
          "location" => verdict.location,
          "reasons" => verdict.reasons,
          "trace" => verdict.trace && trace_hash(verdict.trace)
        }
      end

      def trace_hash(trace)
        {
          "reproduced" => trace.reproduced,
          "message" => trace.message,
          "location" => trace.location,
          "recipe" => trace.recipe,
          "steps" => trace.steps.map do |step|
            {
              "step" => step.text,
              "outcome" => step.outcome.kind.to_s,
              "error" => step.outcome.error,
              "changes" => step.changes.map { |change| { "table" => change.table, "kind" => change.kind.to_s, "id" => change.id, "details" => change.details } }
            }
          end
        }
      end

      def relative(path)
        return "" unless path

        path.to_s.delete_prefix("#{Rails.root}/")
      end

      def number(value)
        value.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
      end

      def paint(text, code)
        @color ? "\e[#{code}m#{text}\e[0m" : text
      end

      def bold(text)
        @color ? "\e[1m#{text}\e[0m" : text
      end

      def dim(text)
        return "" if text.nil? || text.empty?

        @color ? "\e[2m#{text}\e[0m" : text
      end
  end
end
