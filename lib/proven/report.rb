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
    # Said before a property that is not about every state.
    PREFIXES = { sometimes: "(일어날 수 있다) ", step: "(걸음마다) " }.freeze

    def initialize(results, color: false, notes: [])
      @results = results
      @color = color
      @notes = notes
    end

    def text
      lines = []
      @results.each do |result|
        lines.concat(result_lines(result))
        lines << ""
      end
      lines << summary_line
      @notes.each { |note| lines << "#{paint("주의", 33)}  #{note}" }
      lines << unverified_rails unless Proven.verified_rails?
      lines.join("\n")
    end

    # Verdicts by status, plus what stands in the way of calling the run clean:
    # problems, and proofs that had nothing to verify.
    def summary
      counts = Hash.new(0)
      @results.each do |result|
        result.verdicts.each do |verdict|
          counts[verdict.status] += 1
          counts[:assumed] += 1 if verdict.assumptions.any?
        end
        counts[:problems] += result.problems.size
        counts[:nothing_to_verify] += 1 if result.verdicts.empty?
      end
      counts
    end

    def json
      JSON.pretty_generate(
        plain(
          "proven" => VERSION,
          "rails" => Rails.version,
          "rails_verified" => Proven.verified_rails?,
          "summary" => summary.transform_keys(&:to_s),
          "notes" => @notes,
          "proofs" => @results.map { |result| result_hash(result) }
        )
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
        told = result.problems.map { |problem, _| problem.message }
        result.verdicts.each { |verdict| lines.concat(verdict_lines(verdict, told)) }
        if result.verdicts.empty?
          lines << "  #{paint("? 판정 없음", 33)}  확인할 성질이 하나도 없습니다(always, sometimes, 또는 행동 안의 단언)."
        end
        result.problems.each { |problem, trace| lines.concat(problem_lines(problem, trace)) }
        result.notes.each { |note| lines << "  #{paint("주의", 33)}  #{note}" }
        lines
      end

      def world_lines(result)
        world = result.world
        rows =
          if world.initial_rows.nil? then "(setup이 끝나지 않아 알 수 없음)"
          elsif world.initial_rows.empty? then "빈 데이터베이스"
          else world.initial_rows.map { |table, count| "#{table} #{count}행" }.join(", ")
          end
        lines = ["  세계   시작: #{rows}"]
        world.actions.each_with_index do |(name, arguments), index|
          shown = arguments.map { |argument, description| "#{argument}: #{description}" }.join(", ")
          lines << "         #{index.zero? ? "행동:" : "     "} #{name}(#{shown})"
        end
        lines << "         행동: 없음" if world.actions.empty?
        if world.jobs.any?
          lines << "         작업: #{world.jobs.join(", ")} — 큐에 들어간 뒤 언제든, 다른 걸음들 사이 어느 순서로든 실행될 수 있다고 봄"
        end
        world.bounds.each { |bound| lines << "         범위: #{bound.inspect}인 상태만" }
        lines << "         시계: #{world.clock.utc.strftime("%Y-%m-%d %H:%M:%S UTC")}에서 시작. 읽을 때마다 1마이크로초씩 흐르고(나중에 쓴 것이 더 나중 시각), travel로만 크게 움직임"
        if world.scheduled_jobs
          lines << "               예약된 작업을 실행할 때는 시계를 그 예약 시각을 막 지난 때로 옮김(그 전의 중간 시각에 일어나는 일은 보지 않음)"
        end
        if world.stamped_ids
          lines << "               시각을 앞에 담는 id(uuid_v7): 탐색에서는 그 세계의 초까지만 담음(같은 밀리초에 만든 id들처럼, 그 초에 읽은 어느 " \
                   "시각보다도 이르고 서로의 순서는 무작위 부분이 정함). 찾은 실행을 처음부터 다시 할 때와 실제 실행에서는 만든 때의 시각을 " \
                   "밀리초까지 담음(1밀리초라도 뒤에 만든 id가 더 뒤에 옴). id의 순서가 만든 순서여야 하는 앱이라면 만드는 행동에 " \
                   "travel 1.second를 적어, 탐색도 그 순서로 보게 합니다"
        end
        if world.tokens
          lines << "         가정: 무작위로 만든 값(토큰, 비밀번호의 솔트)은 매번 새롭고 서로 다른 값일 뿐, 앱이 그 내용에 따라 다르게 동작하지 않는다(opaque_tokens)"
          lines << "               그래서 같은 걸음을 다시 실행할 때는 그 걸음이 처음 받은 무작위 바이트를 그대로 줌. 찾은 실행을 처음부터 다시 할 때는 새로 뽑음"
        end
        lines
      end

      # How many of the numbers of #levels_line are shown at most.
      LEVELS = 12

      # For a search that ran into a limit: how many new states each number of
      # steps led to. Whether those numbers were still growing tells a world that
      # has no end, or one far too wide, from one that was nearly done.
      def levels_line(stats)
        counts = stats.levels.map { |count| number(count) }
        shown = counts.size > LEVELS ? ["…", *counts.last(LEVELS)] : counts
        partial = stats.levels.size - 1 > stats.complete_depth
        whole = stats.levels.first(stats.complete_depth + 1)
        trend =
          if whole.size < 3 || whole[-1] == whole[-2] then ""
          elsif whole[-1] > whole[-2] then " - 다 본 데까지는 걸음이 늘수록 새 상태가 더 많이 나왔습니다"
          else " - 다 본 데까지는 새로 나오는 상태가 줄어들고 있었습니다"
          end
        "         걸음 수마다 새로 나온 상태(0걸음부터): #{shown.join(" → ")}" \
          "#{"(마지막 #{stats.levels.size - 1}걸음째는 다 보지 못한 수)" if partial}#{trend}"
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
        if stats.shapes && stats.shapes < stats.states
          lines << "         (시각의 앞뒤 순서만 다른 상태를 하나로 치면 #{number(stats.shapes)}개입니다. 어느 일이 먼저 일어났는지가 시각에 남는 한, 그 순서도 상태입니다)"
        end
        lines << levels_line(stats) if stats.levels && stats.levels.size >= 3
        bounded = result.world.bounds.any?
        if stats.varied && !stats.varied.empty?
          parts = stats.varied.map { |part, count, span| "#{part}(#{number(count)}가지#{": #{span}" if span})" }
          lines << "         상태마다 값이 가장 여러 가지였던 것: #{parts.join(", ")}"
          lines <<
            if bounded
              "         범위(bound)가 있는데도 한도 안에 끝나지 않았습니다. 위의 것 가운데 범위가 묶지 않는 것이 전에 없던 값을 계속 갖는다면, 그것에도 범위를 정하세요."
            else
              "         무언가가 전에 없던 값을 계속 갖는 동안에는 세계가 닫히지 않습니다. 그런 것이 있으면 bound로 범위를 정해 그 안에서 증명하세요."
            end
        end
        if stats.levels && bounded
          lines << "         #{stats.varied && !stats.varied.empty? ? "모두 묶여 있다면" : "범위(bound)가 있는데도 한도 안에 끝나지 않았습니다:"} 범위 안의 상태가 " \
                   "한도보다 많은 것입니다. 범위를 더 좁히거나, 행동의 인자가 가질 수 있는 값을 줄이거나, 성질마다 필요한 행동만 남긴 증명으로 나누거나, " \
                   "한도를 늘리세요(--max-states, --max-seconds)."
        end
        if stats.varied && !stats.varied.empty?
          # The examples name the table the report has just named (and the model a
          # table of that name usually belongs to), so that they can be pasted.
          # (An id that is a number counts the rows that were ever made. One that is
          # not - a UUID - counts nothing: the largest of them says nothing about
          # how many there have been.)
          made, counted = stats.varied.filter_map { |part, _, span| (table = part[/\A(\w+) 표의 (?:다음 id|id 열)\z/, 1]) && [table, !span.nil?] }.first
          if made && counted
            lines << "         (행을 만들었다 지우기를 되풀이하면 행의 수는 그대로여도 id는 계속 새 값이 됩니다. 행의 수가 아니라 만든 횟수로 범위를 정하세요. " \
                     "예: bound \"#{made} 행은 세 번까지 만든다\" do #{made.classify}.maximum(:id).to_i <= 3 end)"
          elsif made
            lines << "         (#{made} 표의 id는 수가 아니라 행마다 새로 정해지는 값입니다. 행을 만들었다 지우기를 되풀이하면 행의 수는 그대로여도 전에 없던 id가 " \
                     "계속 생깁니다. 행의 수가 아니라 만든 횟수로 범위를 정하되, 그 횟수는 id로 셀 수 없으니 증명의 변수로 세세요. " \
                     "예: 만드는 행동 안에서 @made = @made.to_i + 1, 그리고 bound \"#{made} 행은 세 번까지 만든다\" do @made.to_i <= 3 end)"
          end
          if (table, column = stats.varied.filter_map { |part, *| part.match(/\A(\w+) 표의 (lock_version|\w+_count|\w*version) 열\z/)&.captures }.first)
            lines << "         (고칠 때마다 올라가는 수 - lock_version, 카운터 - 도 상태입니다. 그 값에도 범위를 정하세요. " \
                     "예: bound \"두 번까지 고친다\" do #{table.classify}.maximum(:#{column}).to_i <= 2 end)"
          end
        end
        stepwise = result.verdicts.any? { |verdict| verdict.kind == :step }
        stats.cut.each do |bound, count|
          lines << "         범위 #{bound.inspect} 밖으로 나간 실행 #{number(count)}번은 거기서 멈춤 → 범위 밖 상태에서는 아무것도 확인하지 않았습니다" \
                   "#{" (그 걸음의 앞뒤도 견주지 않았습니다)" if stepwise}"
        end
        if stats.audited
          lines << "         재확인: 새 프로세스에서 모든 실행을 다른 순서로, 시계의 박자를 바꿔서 다시(#{number(stats.rechecked)}번), 모든 확인을 다시(#{number(stats.rechecked_checks)}번) → 모두 처음과 같은 결과"
          if stats.unloaded.to_i.positive?
            lines << "                 걸음마다 그 걸음만 실행하는 새 프로세스(#{number(stats.unloaded_groups)}개)에서, 탐색 때보다 덜 로드된 채로 실행될 수 있는 " \
                     "실행(#{number(stats.unloaded)}번)을 한 번 더 → #{stats.load_walks.to_i.zero? ? "같은 결과" : "#{number(stats.load_walks)}번이 달랐고, 그 걸음들은 빈 데이터베이스에서 거기까지 실제로 걸어가 실행해 보니 탐색 때와 같았음"}"
          end
          if stats.fresh_starts.to_i.positive?
            which = stats.fresh_starts >= stats.states ? "모든 상태(#{number(stats.states)}개)" : "상태 #{number(stats.states)}개 가운데 고르게 뽑은 #{number(stats.fresh_starts)}개"
            lines << "                 #{which}에서, 저마다 새로 띄운 프로세스로 확인과 거기서 나가는 실행(#{number(stats.fresh_runs.to_i)}번)을 한 번 더 → 같은 결과"
          end
          if stats.redrawn.to_i.positive?
            lines << "                 브라우저의 세션 id·CSRF 토큰은 새로 뽑은 것으로 바꿔서 실행(상태 #{number(stats.redrawn)}개) → 같은 결과"
          end
          if (anew = stats.anew)
            times = anew[:passes].to_i > 1 ? "#{anew[:passes]}번" : "한 번"
            each = anew[:passes].to_i > 1 ? "번번이 " : ""
            came =
              if anew[:values].zero? then "같은 결과(상태에 남은 무작위 값이 없어, 달라진 값도 없음)"
              else
                "무작위로 만든 긴 값 #{number(anew[:values])}개가 #{each}탐색 때의 값 하나와 일대일로 짝을 이루는 새 값이었고, 그 밖에는 같은 결과"
              end
            lines << "                 무작위 바이트를 새로 뽑아서 온 세계를 #{times} 더: #{each}상태 #{number(anew[:states])}개를 다시 만들고 실행 " \
                     "#{number(anew[:runs])}번과 모든 확인을 다시 → #{came}"
            if (few = anew[:few]) && few[:steps].to_i.positive?
              lines << "                 무작위 바이트를 한 번에 48비트 미만으로 받은 곳(setup이나 걸음) #{number(few[:steps])}군데는 그 바이트만 새로 뽑아서 " \
                       "다시 실행(#{number(few[:runs])}번) → 그 바이트에 달린 값은 상태에 없거나, 그런 바이트 여럿이 모여 48비트를 채운 " \
                       "값이었습니다"
            end
            unless anew[:values].zero?
              again = anew[:redrawn].to_i.zero? ? "" : "(그러느라 #{number(anew[:redrawn])}번 다시 뽑음)"
              shown = "id가 무작위인 레코드의 first, find_each의 순서처럼 값의 크기 순서에 기대는 코드는 여기서 드러납니다."
              order =
                if anew[:unturned].to_i.zero?
                  "첫 번째에는 같은 열에 함께 있는 값들의 크기 순서가 탐색 때와 반대가 되게 뽑았습니다#{again}: #{shown}"
                elsif anew[:owed].to_i.zero?
                  "첫 번째에는 같은 열에 함께 있는 값들의 크기 순서가 탐색 때와 반대가 되게 뽑았고, 그때 그러지 못한 값의 쌍(상태 " \
                    "#{number(anew[:unturned])}개에서)은 그 뒤의 실행에서 뒤바꿔 뽑았습니다#{again}: #{shown}"
                else
                  # (Why a pair stays as it was: all that can be told here is what
                  # may have kept it so. An id that begins with the time it was made
                  # at keeps its place among ids of other seconds whatever is drawn.)
                  kept = "한 걸음이 그런 값을 여럿 만들거나, 값이 다른 열로 옮겨졌습니다"
                  kept = "한 걸음이 그런 값을 여럿 만들었거나, 값이 다른 열로 옮겨졌거나, 시각을 앞에 담는 id여서 만든 초가 다른 둘의 순서가 뽑기로는 바뀌지 않습니다" if result.world.stamped_ids
                  "첫 번째에는 같은 열에 함께 있는 값들의 크기 순서가 탐색 때와 반대가 되게 뽑으려 했고, 그때 그러지 못한 값의 쌍은 그 뒤의 " \
                    "실행에서 뒤바꿔 뽑으려 했지만, 이웃한 값의 쌍 #{number(anew[:owed])}개는 끝내 뒤바뀐 순서로 실행해 보지 못했습니다(#{kept})" \
                    "#{again}: #{shown.sub("여기서 드러납니다.", "그 쌍들 말고는 여기서 드러납니다.")}"
                end
              lines << "                 (#{order}"
              lines << "                  그 밖에는 다른 값으로 #{times} 해 본 것입니다. 값의 다른 성질 - 어떤 글자로 시작하는지, 셋 이상의 값이 놓이는 다른 순서 - 에 " \
                       "기대는 코드는 드러나지 않을 수 있고, 그런 코드가 없다는 것은 증명에 적은 가정입니다)"
            end
          end
          if stats.walked.to_i.positive?
            which = stats.walked >= stats.states ? "모든 상태(#{number(stats.states)}개)" : "상태 #{number(stats.states)}개 가운데 고르게 뽑은 #{number(stats.walked)}개"
            lines << "                 #{which}까지, 저마다 새로 띄운 프로세스가 빈 데이터베이스에서 느린 시계로 다시 걸어가 봄(#{number(stats.walked_runs.to_i)}걸음. " \
                     "걸음마다 그 앞에 #{number(stats.gap.to_i)}마이크로초, 시계를 읽을 때마다 #{number(stats.pace)}마이크로초) → 같은 결과"
            if stats.pace < 1000
              lines << "                 (한 길에서 시계를 읽는 횟수가 많아, 한 걸음 안에서 이어 읽는 두 시각 사이는 1밀리초까지 벌리지 못했습니다)"
            end
            if stats.stood_in.to_i.positive?
              lines << "                 (증명의 변수에 든 식별자 - ETag처럼 16자리가 넘는 16진수, Rails가 서명한 토큰 - 는 느린 시계에서 값이 달랐습니다. 한 길에서 많게는 " \
                       "#{number(stats.stood_in)}개가 그랬고, 저마다 탐색 때의 값 하나와 걷는 내내 일대일로 짝을 이뤘으며, 그 밖의 상태와 모든 걸음·확인의 결과는 같았습니다)"
            end
          end
          if stats.late.to_i.positive?
            which = stats.late >= stats.states ? "모든 상태" : "고르게 뽑은 #{number(stats.late)}개"
            lines << "                 #{which}까지, 시계를 초의 뒷부분(0.6초 지난 때)에서 시작해서도 한 번씩 → 같은 결과"
          end
          if stats.apart.to_i.positive?
            which = stats.apart >= stats.states ? "모든 상태" : "고르게 뽑은 #{number(stats.apart)}개"
            lines << "                 #{which}까지, 걸음마다 그 앞에 1초를 두고도 한 번씩(#{number(stats.apart_runs.to_i)}걸음" \
                     "#{stats.aligned ? ". 거기서 나가는 걸음은 분이 바뀐 직후에 오게 맞춤" : ""}) → 시각 말고는 같은 결과. " \
                     "1초보다 긴 시간(분, 날)이 흐르는 경우는 travel을 쓰는 걸음을 적어야 봅니다"
          elsif stats.waits
            lines << "                 걸음과 걸음 사이에 시간이 흐르는 경우는, 아무 때나 밟을 수 있는 '1초만 보내는 걸음'(#{stats.waits.join(", ")})이 " \
                     "끼어든 실행들로 봤습니다(그 걸음을 밟은 만큼만 흐릅니다. 걸음마다 1초를 두는 재확인은 따로 하지 않음)"
          end
          if (stamped = stats.stamped)
            # (Each kind of pass - within one second, a second before every step -
            # was made at two paces: see Explorer#audit_stamps.)
            stamped.group_by { |pass| pass[:wait].to_i }.sort.each do |wait, passes|
              paces = passes.map { |pass| "#{number(pass[:stride])}마이크로초" }.join(", 또 한 번은 ")
              sizes = "상태 #{number(passes.first[:states])}개, #{number(passes.sum { |pass| pass[:runs] })}걸음"
              lines <<
                if wait.zero?
                  "                 시각을 앞에 담는 id(uuid_v7)에 만든 때의 시각을 밀리초까지 담고, 무작위로 만든 값을 새로 뽑아 온 세계를 " \
                  "#{number(passes.size)}번 더(#{sizes}. 걸음마다 그 앞에 #{number(passes.first[:gap])}마이크로초, 시계는 읽을 때마다 한 번은 #{paces}) → " \
                  "그 id 말고는 같은 결과: 나중에 만든 id가 더 뒤에 오고 id에 담긴 시각이 먼저 읽은 시각보다 나중일 때에도 앱이 같은 일을 했습니다"
                else
                  "                 그렇게 걸음마다 그 앞에 #{wait}초와 #{number(passes.first[:gap])}마이크로초를 두고도 #{number(passes.size)}번(#{sizes}) → " \
                  "시각과 그 id 말고는 같은 결과"
                end
            end
            if stamped.any? { |pass| pass[:gap] < 1000 || (pass[:stride] > 1 && pass[:stride] < 1000) }
              lines << "                 (한 길에서 시계를 읽는 횟수나 걸음의 수가 많아, 잇달아 만든 두 id 사이를 1밀리초까지 벌리지는 못했습니다)"
            end
          end
        elsif stats.closed
          lines << "         재확인: 끝내지 못함 → 아무것도 증명됐다고 하지 않습니다"
        end
        if (pursuit = stats.pursuit)
          reach =
            if pursuit.broken.to_i.positive? then Result.broken_text(pursuit.broken)
            elsif pursuit.exhausted then "이 세계에서 걸음을 이어 갈 수 있는 순서 전부를 한 번씩"
            elsif pursuit.depth.positive? then "#{pursuit.depth}걸음 이하의 순서는 모두 한 번씩"
            else "한 걸음짜리도 다 보지는 못함"
            end
          lines <<
            if pursuit.pause
              "         실제 실행: 시각들이 더 떨어져 있으면 달라지는 세계라서, 걸음마다 그 앞에 #{number(pursuit.pause)}마이크로초를 두고 " \
                "실행 #{number(pursuit.paths)}개를 짧은 것부터 각각 새 프로세스에서 빈 데이터베이스로 실행함(#{reach})"
            elsif pursuit.manner&.first == :apart
              "         실제 실행: 걸음 사이에 1초가 지나면 달라지는 세계라서, #{starting(pursuit.manner)}걸음마다 그 앞에 #{number(pursuit.manner[1])}초를 두고 " \
                "실행 #{number(pursuit.paths)}개를 짧은 것부터 각각 새 프로세스에서 빈 데이터베이스로 실행함(#{reach})"
            elsif pursuit.manner
              "         실제 실행: 초 안의 어디쯤에서 실행되느냐에 따라 달라지는 세계라서, 시계를 초의 뒷부분(#{late(pursuit.manner[1])}초 지난 때)에서 " \
                "시작해 실행 #{number(pursuit.paths)}개를 짧은 것부터 각각 새 프로세스에서 빈 데이터베이스로 실행함(#{reach})"
            else
              "         실제 실행: 탐색이 본 것을 믿을 수 없어, 실행 #{number(pursuit.paths)}개를 짧은 것부터 " \
                "각각 새 프로세스에서 빈 데이터베이스로 실행함(#{reach})"
            end
        end
        lines << "         걸린 시간 #{format("%.1f", stats.seconds)}초"
        lines
      end

      # +told+ are the problems, which are printed in full once, below the verdicts.
      def verdict_lines(verdict, told = [])
        # (A verdict that rests on an assumption of the proof says so where it
        # says what it is.)
        assumed = verdict.assumptions.any? ? "가정 아래 " : ""
        label = "#{MARKS[verdict.status]} #{assumed}#{LABELS[verdict.status]}"
        prefix = PREFIXES.fetch(verdict.kind, "")
        lines = ["  #{paint(label, COLORS[verdict.status])}  #{prefix}#{verdict.description}  #{dim(verdict.location)}"]
        if verdict.kind == :sometimes && verdict.status == :refuted
          lines[0] = "  #{paint("✘ #{assumed}거짓", 31)}  #{prefix}#{verdict.description}  #{dim(verdict.location)}"
        end
        # A bounded proof's limits are spelled out once, in the search summary above.
        unless verdict.status == :proved_within_bounds
          own = verdict.reasons - told
          shared = verdict.reasons.size - own.size
          lines << "      아래 '문제'#{shared > 1 ? " #{shared}가지" : ""} 때문에 판정하지 못했습니다." if shared.positive?
          own.each { |reason| lines << "      #{reason}" }
        end
        lines.concat(trace_lines(verdict)) if verdict.trace
        lines
      end

      def trace_lines(verdict)
        trace = verdict.trace
        lines = []
        if trace.reproduced && verdict.status == :unknown
          lines << "      빈 데이터베이스에서 처음부터 다시 실행해도 같았습니다:"
        elsif trace.reproduced && trace.pauses
          lines << "      빈 데이터베이스에서 처음부터, 걸음마다 그 앞에 시간을 두고 다시 실행해 재현했습니다" \
                   "(#{trace.pauses.map { |_, gap| "#{number(gap)}마이크로초" }.join(", ")}로 세 번):"
        elsif trace.reproduced && trace.manner&.first == :apart
          lines << "      빈 데이터베이스에서 처음부터, #{starting(trace.manner)}걸음마다 그 앞에 #{number(trace.manner[1])}초를 두고 다시 실행해 재현했습니다:"
        elsif trace.reproduced && trace.manner
          lines << "      빈 데이터베이스에서 처음부터, 시계를 초의 뒷부분(#{late(trace.manner[1])}초 지난 때)에서 시작해 다시 실행해 재현했습니다:"
        elsif trace.reproduced
          lines << "      빈 데이터베이스에서 처음부터 다시 실행해 재현했습니다:"
        elsif trace.inherited || trace.runs
          lines << "      다시 실행한 과정(같은 일이 일어났지만, 위에 적은 이유로 재현으로 치지 않음):"
        elsif trace.steps.any?
          lines << "      다시 실행한 과정(재현되지 않음):"
        end
        lines << "        (setup 직후의 시작 상태)" if trace.steps.empty? && trace.reproduced
        trace.steps.each_with_index do |step, index|
          lines << "        #{index + 1}. #{step.text}#{outcome_text(step.outcome)}"
          lines << "             시계가 #{duration(step.clock_moved)} 흐름" unless step.clock_moved.to_r.zero?
          step.changes.each { |change| lines << "             #{change_text(change)}" }
          lines << "             (바뀐 것 없음)" if step.changes.empty? && step.clock_moved.to_r.zero?
        end
        if !trace.reproduced
          # nothing to conclude from a run that did not come out the same
        elsif verdict.suspect
          shown = trace.message ? ": #{trace.message.to_s.strip.gsub("\n", "\n        ")}#{trace.location ? "  (#{trace.location})" : ""}" : ""
          lines << "      #{verdict.kind == :sometimes ? "이 상태에서 참이 됨" : broken_at(verdict)}#{shown}"
          lines << "      (위에 적은 이유로 #{verdict.kind == :sometimes ? "증거" : "반례"}로 삼지 않습니다)"
        elsif verdict.status == :unknown
          lines << "      #{verdict.kind == :step ? "마지막 걸음의 앞뒤를 견주는 데서" : "이 상태에서"} 확인 블록이 참인지 거짓인지 답을 내지 못합니다(이유는 위에)."
        elsif verdict.kind == :sometimes
          lines << "      이 상태에서 참이 됩니다."
        elsif trace.message
          lines << "      #{broken_at(verdict)}: #{trace.message.to_s.strip.gsub("\n", "\n        ")}#{trace.location ? "  (#{trace.location})" : ""}"
        end
        if trace.reproduced && trace.runs
          drew = trace.drew ? " 이 실행에서 앱은 무작위로 수를 뽑습니다: #{trace.drew[0]} — #{trace.drew[1]}." : ""
          timed = trace.timed ? " 씨앗이 시각이라서, 실행마다 시작 시각을 1분씩 늦춰 가며 실행했습니다." : ""
          lines << "      (새 프로세스에서 처음부터 #{trace.runs[1]}번 실행했고, #{trace.runs[0]}번 모두 같았습니다.#{drew}#{timed})"
        end
        if trace.reproduced && !verdict.suspect && verdict.status != :unknown
          if trace.apart == false then lines << (trace.bound ? bound_line(trace) : apart_line(trace))
          elsif trace.slow then lines << unsettled_line(trace)
          end
        end
        lines
      end

      # (for a run of which it could not be found out whether it shows with a
      # second before each of its steps)
      def unsettled_line(trace)
        "      (걸음마다 그 앞에 1초를 두고도 일어나는 일인지는 알아내지 못했습니다: 그렇게 처음부터 다시 실행했을 때는 #{trace.slow}. " \
          "걸음을 곧바로 이어 실행하면 위에 적은 대로 재현됩니다.)"
      end

      # (for a run that does not show with a second before each of its steps, and
      # does when it begins a second later)
      def apart_line(trace)
        if trace.steps.size == 1
          return "      (setup에 곧바로 이어 걸음을 실행할 때 일어나는 일입니다: 걸음 앞에 1초를 두고 처음부터 다시 실행했을 때는 일어나지 " \
                 "않았습니다. setup에 이어 곧바로 걸음을 실행하는 테스트나 스크립트에서는 재현되고, 손으로 천천히 따라 하면 재현되지 않습니다.)"
        end

        "      (걸음과 걸음 사이가 1초가 안 될 때 일어나는 일입니다: 걸음마다 그 앞에 1초를 두고 처음부터 다시 실행했을 때는 일어나지 " \
          "않았습니다. 걸음을 곧바로 이어 실행하는 테스트나 스크립트에서는 재현되고, 손으로 천천히 따라 하면 재현되지 않습니다.)"
      end

      # (for a run that does not show when it begins a second later, either)
      def bound_line(trace)
        "      (실행을 시작하는 시각에 달린 일입니다: 같은 걸음을 1초 뒤에 시작했을 때도, 걸음마다 그 앞에 1초를 두었을 때도 일어나지 " \
          "않았습니다. 시계를 #{Time.at(trace.bound).utc.strftime("%Y-%m-%d %H:%M:%S UTC")}에 맞추고 걸음을 곧바로 이어 실행하면 재현되고" \
          "(travel_to), 다른 시각에는 재현되지 않을 수 있습니다. 앱이 '지금이 몇 초인가'를 수로 바꿔 쓰는 곳을 살펴보세요.)"
      end

      # How far into a second, in seconds: 600000 is "0.6".
      def late(microseconds)
        format("%.6f", microseconds / 1_000_000.0).sub(/0+\z/, "")
      end

      # (for a manner that says when its runs begin)
      def starting(manner)
        case manner[2]
        when Integer then "시계를 #{Time.at(manner[2]).utc.strftime("%Y-%m-%d %H:%M:%S UTC")}에 맞추고 "
        when :aligned then "실행마다 마지막 걸음이 분이 바뀐 직후에 오게 시계를 맞추고 "
        else ""
        end
      end

      def manner_data(manner)
        return nil unless manner

        data = { "kind" => manner.first.to_s, "amount" => manner[1] }
        data["starts_at"] = Time.at(manner[2]).utc.iso8601 if manner[2].is_a?(Integer)
        data["aligned"] = true if manner[2] == :aligned
        data
      end

      # A step property is broken by a step, not in a state.
      def broken_at(verdict)
        verdict.kind == :step ? "마지막 걸음에서 깨짐" : "여기서 깨짐"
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
        when :missing then "  → 실행할 수 없음(#{outcome.message})"
        else ""
        end
      end

      def change_text(change)
        row = "#{change.table}##{change.id}"
        case change.kind
        when :note then "#{change.table}  #{change.details}"
        when :header, :counter then "#{change.table}  #{change.details.map { |name, (from, to)| "#{name}: #{from} → #{to}" }.join(", ")}"
        when :insert then "+ #{row}  #{change.details.map { |column, value| "#{column}: #{value.inspect}" }.join(", ")}"
        when :delete then "- #{row}  #{change.details.map { |column, value| "#{column}: #{value.inspect}" }.join(", ")}"
        else "#{row}  #{change.details.map { |column, (from, to)| "#{column}: #{from_to(from, to)}" }.join(", ")}"
        end
      end

      # Two values that print alike but are stored differently are told apart by
      # how SQLite stores them.
      def from_to(from, to)
        return "#{from.inspect} → #{to.inspect}" unless from.inspect == to.inspect

        "#{from.inspect}(#{storage(from)}) → #{to.inspect}(#{storage(to)})"
      end

      def storage(value)
        case value
        when nil then "NULL"
        when Integer then "INTEGER"
        when Float then value.zero? && (1 / value).negative? ? "REAL, 음의 0" : "REAL"
        when String then value.encoding == Encoding::BINARY ? "BLOB" : "TEXT"
        else value.class.name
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
        parts << "(가정 아래의 판정 #{counts[:assumed]})" if counts[:assumed].positive?
        parts << "문제 #{counts[:problems]}" if counts[:problems].positive?
        parts << "판정 없는 증명 #{counts[:nothing_to_verify]}" if counts[:nothing_to_verify].positive?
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
            "clock" => result.world.clock.utc.iso8601,
            "jobs" => result.world.jobs,
            "scheduled_jobs" => result.world.scheduled_jobs ? true : false,
            "assumptions" => result.world.tokens ? ["opaque_tokens"] : []
          },
          "search" => {
            "states" => stats.states,
            "shapes" => stats.shapes,
            "varied" => stats.varied,
            "levels" => stats.levels,
            "transitions" => stats.transitions,
            "longest_path" => stats.longest_path,
            "closed" => stats.closed,
            "stopped" => stats.stopped,
            "complete_depth" => stats.complete_depth,
            "cut" => stats.cut,
            "audited" => stats.audited,
            "fresh_starts" => stats.fresh_starts,
            "fresh_runs" => stats.fresh_runs,
            "redrawn" => stats.redrawn,
            "anew" => stats.anew&.transform_keys(&:to_s),
            "walked" => stats.walked,
            "walked_runs" => stats.walked_runs,
            "pace" => stats.pace,
            "gap" => stats.gap,
            "unloaded" => stats.unloaded,
            "unloaded_groups" => stats.unloaded_groups,
            "load_walks" => stats.load_walks,
            "stood_in" => stats.stood_in,
            "waits" => stats.waits,
            "apart" => stats.apart,
            "apart_runs" => stats.apart_runs,
            "late" => stats.late,
            "aligned" => stats.aligned,
            "stamped" => stats.stamped&.map { |pass| pass.transform_keys(&:to_s) },
            "pursuit" => stats.pursuit && {
              "paths" => stats.pursuit.paths, "depth" => stats.pursuit.depth, "exhausted" => stats.pursuit.exhausted, "pause" => stats.pursuit.pause,
              "broken" => stats.pursuit.broken.to_i,
              "manner" => manner_data(stats.pursuit.manner)
            },
            "rechecked" => stats.rechecked,
            "rechecked_checks" => stats.rechecked_checks,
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
          "suspect" => verdict.suspect ? true : false,
          "assumptions" => verdict.assumptions.map(&:to_s),
          "trace" => verdict.trace && trace_hash(verdict.trace)
        }
      end

      def trace_hash(trace)
        {
          "reproduced" => trace.reproduced,
          "pauses" => trace.pauses&.map { |stride, gap| { "stride" => stride, "gap" => gap } },
          "manner" => manner_data(trace.manner),
          "apart" => trace.apart,
          "inherited_draw" => trace.inherited && { "what" => trace.inherited[0], "where" => trace.inherited[1] },
          "draw" => trace.drew && { "what" => trace.drew[0], "where" => trace.drew[1] },
          "runs" => trace.runs && { "same" => trace.runs[0], "made" => trace.runs[1] },
          "clock_seed" => trace.timed && { "what" => trace.timed[0], "where" => trace.timed[1] },
          "start_bound" => trace.bound && Time.at(trace.bound).utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
          "message" => trace.message,
          "location" => trace.location,
          "recipe" => trace.recipe,
          "steps" => trace.steps.map do |step|
            {
              "step" => step.text,
              "outcome" => step.outcome.kind.to_s,
              "error" => step.outcome.error,
              "clock_moved" => step.clock_moved.to_f,
              "changes" => step.changes.map { |change| { "table" => change.table, "kind" => change.kind.to_s, "id" => change.id, "details" => change.details } }
            }
          end
        }
      end

      def relative(path)
        return "" unless path

        path.to_s.delete_prefix("#{Rails.root}/")
      end

      # The same data with every string made valid UTF-8, which JSON requires.
      # Bytes that are not text (a blob, a broken string) are shown, not kept.
      def plain(value)
        case value
        when Hash then value.to_h { |key, item| [plain(key), plain(item)] }
        when Array then value.map { |item| plain(item) }
        when String
          text = value.encoding == Encoding::UTF_8 ? value : value.dup.force_encoding(Encoding::UTF_8)
          text.valid_encoding? ? text : text.scrub("\uFFFD")
        when Float then value.finite? ? value : value.to_s
        else value
        end
      end

      def duration(seconds)
        seconds = seconds.to_r
        whole = seconds.floor
        parts = []
        parts << "#{whole / 86_400}일" if whole >= 86_400
        parts << "#{whole % 86_400 / 3600}시간" if whole % 86_400 >= 3600
        parts << "#{whole % 3600 / 60}분" if whole % 3600 >= 60
        rest = seconds - whole + whole % 60
        parts << "#{rest.denominator == 1 ? rest.to_i : rest.to_f}초" unless rest.zero?
        parts.join(" ")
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
