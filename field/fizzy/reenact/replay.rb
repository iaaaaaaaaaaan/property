# Proven이 --json으로 적은 반례의 걸음(recipe)을 Proven 없이 그대로 밟는다: 빈 DB → 증명의 setup → 걸음들 → 깨졌다고 한 그 성질.
#   cd <앱> && bin/rails runner --skip-executor -e test <이 파일> <proven --json 파일>
# 여기 있는 Proven::Proof는 walk.rb의 것과 같은, 이름만 같은 대역이다(gem은 로드하지 않는다. 확인하고 멈춘다). 시계는 진짜 시계다
# (travel로 보낸 만큼만 더한다).
#
# 이 앱의 id는 실행할 때마다 새로 뽑히는 uuid라서, Proven이 적은 id를 그대로 쓸 수 없다.
#   - 행동의 인자: Proven이 적어 준 자리("stood": 그 실행에서 cards#1의 id에 있는 값)에서 읽는다.
#   - 작업: Proven이 그 작업이 받은 레코드의 자리를 적어 주었으면("stood"에 "record"가 있다) 그 자리에 id가 적힌 레코드를 받은
#     작업을 큐에서 찾는다. 적어 주지 않았으면(그 기능이 없던 엔진의 JSON, 새로 뽑히는 값을 받지 않은 작업) 큐에서 몇 번째였는지로
#     고른다: Proven이 걸음마다 적은 "큐  + …"를 따라 그 실행의 큐를 다시 세어 얻는다.
#   - 어느 쪽이든 걸음마다 큐를 Proven의 기록과 견준다. 길이나 작업의 종류가 어긋나면 거기서 멈추고 "재현 안 됨"이라고 한다.
# 마지막 줄은 JSON 한 줄이다: {"counterexamples": n, "reproduced_without_proven": true|false}
abort "Proven gem이 로드되어 있습니다" if defined?(Proven) || $LOADED_FEATURES.any? { |path| path.end_with?("/lib/proven.rb") || path.include?("/lib/proven/") }
require "json"
require "minitest/assertions"
require_relative "support"

$ahead = 0
Time.singleton_class.prepend(Module.new { def now(...) = $ahead.zero? ? super : super + $ahead })

module Proven
  class Proof
    include Minitest::Assertions
    include ActiveSupport::Testing::Assertions
    include ActionDispatch::Integration::Runner
    attr_writer :assertions

    def assertions = @assertions ||= 0
    def app = Rails.application
    def pending_jobs = ActiveJob::Base.queue_adapter.enqueued_jobs.map { |job| job["job_class"] }
    def travel(duration) = $ahead += duration

    class << self
      def world = @world ||= Hash.new { |hash, key| hash[key] = [] }
      def inherited(proof) = ($proof = proof)
      def setup(&block) = world[:setup] << block
      def action(name, **domains, &block) = world[:action] << [ name, domains, block ]
      def always(text, &block) = world[:always] << [ text, block ]
      def sometimes(text, &block) = world[:sometimes] << [ text, block ]
      def bound(text, &block) = world[:bound] << [ text, block ]
      def every_step(text, watch:, &block) = world[:step] << [ text, watch, block ]
      def opaque_tokens(*) = nil
      alias budget opaque_tokens
      alias clock opaque_tokens
    end
  end
end

class Deviation < StandardError; end

# 그 실행에서 +place+(표, rowid, 열)에 있는 값을 기본 키로 가진 레코드.
def record_at(model, place)
  connection = ActiveRecord::Base.connection
  inner = "SELECT #{connection.quote_column_name(place.fetch("column"))} FROM #{connection.quote_table_name(place.fetch("table"))} WHERE rowid = #{Integer(place.fetch("rowid"))}"
  model.unscoped.where("#{model.quoted_table_name}.#{connection.quote_column_name(model.primary_key)} = (#{inner})").first ||
    raise(Deviation, "#{place["table"]}##{place["rowid"]}의 #{place["column"]}에 있는 값을 가진 #{model.name}이 없다")
end

# 작업이 받은 것(+value+: Proven의 실행에서 큐에 적혀 있던 그대로)을 이 실행의 것으로: 자리가 적힌 글은 그 자리에 지금 있는 값으로,
# 레코드의 주소(GlobalID)는 그 자리에 id가 적힌 레코드의 지금 주소로 바꾼다.
def here(value, stood)
  case value
  when String
    place = stood[value]
    if place.nil? then value
    elsif place["record"] then record_at(place.fetch("record").constantize, place).to_global_id.to_s
    else
      connection = ActiveRecord::Base.connection
      connection.select_value("SELECT #{connection.quote_column_name(place.fetch("column"))} FROM #{connection.quote_table_name(place.fetch("table"))} WHERE rowid = #{Integer(place.fetch("rowid"))}")
    end
  when Array then value.map { |item| here(item, stood) }
  when Hash then value.transform_values { |item| here(item, stood) }
  else value
  end
end

def argument(value, place)
  return value unless value.is_a?(Hash)

  if value.key?("record")
    model = value.fetch("record").constantize
    place ? record_at(model, place) : model.unscoped.find(value.fetch("id"))
  elsif value.key?("duration") then value["duration"]["value"].seconds
  else raise Deviation, "이 스크립트가 모르는 인자: #{value.inspect}"
  end
end

report = JSON.parse(File.read(ARGV.fetch(0)))
found = 0
all_reproduced = true

report.fetch("proofs").each do |judged|
  load judged.fetch("file")
  world = $proof.world
  judged.fetch("verdicts").select { |verdict| verdict["status"] == "refuted" }.each do |verdict|
    found += 1
    recipe, shown = verdict.dig("trace", "recipe"), verdict.dig("trace", "steps")
    puts "#{verdict["description"]}  (#{File.basename(verdict["location"].to_s)})"
    broken = nil
    picked = 0
    begin
      Reenact.empty_database!
      Current.reset
      $ahead = 0
      proof = $proof.new
      world[:setup].each { |block| proof.instance_exec(&block) }
      # Proven이 본 큐: setup이 남긴 작업은 적혀 있지 않으니 자리만 안다(nil). 그 뒤로는 걸음마다 적힌 "+ …"가 차례로 붙는다.
      theirs = Array.new(Reenact.queue.size)
      watched = world[:step].find { |text, _, _| text == verdict["description"] } if verdict["kind"] == "step"
      recipe.zip(shown).each_with_index do |(step, told), index|
        last = index == recipe.size - 1
        # 다음 걸음에 앞 걸음이 읽어 둔 연관이 남지 않게, 변수에 든 레코드를 다시 읽는다.
        proof.instance_variables.each { |name| (value = proof.instance_variable_get(name)).is_a?(ActiveRecord::Base) && proof.instance_variable_set(name, value.class.find(value.id)) }
        was = proof.instance_exec(&watched[1]) if watched && last
        puts "  #{index + 1}. #{told["step"].sub(/  ← .*/, "")}"
        begin
          if step["action"]
            _, _, block = world[:action].find { |name, _, _| name.to_s == step["action"] } || raise(Deviation, "증명에 없는 행동: #{step["action"]}")
            taken = step.fetch("args").to_h { |name, value| [ name.to_sym, argument(value, step.dig("stood", name)) ] }
            proof.instance_exec(**taken, &block)
          else
            text = told["step"].sub(/  ← .*/, "").delete_prefix("(작업) ")
            if step["stood"] # Proven이 가리킨 자리로 고른다
              wanted = here(step.fetch("arguments"), step["stood"])
              at = Reenact.queue.index { |entry| entry["job_class"] == step["job"] && entry["arguments"] == wanted } ||
                   raise(Deviation, "보고서가 가리키는 자리의 값을 받은 #{step["job"]}이 큐에 없다")
              mirror = theirs[at].nil? ? at : theirs.index(text)
              raise Deviation, "Proven의 기록에는 그 작업이 큐에 없다: #{text}" if mirror.nil?
              picked += 1
            else # 큐에서 몇 번째였는지로 고른다
              at = theirs.index(text)
              if at.nil? # setup이 남긴 작업 가운데 하나다: 같은 종류가 하나뿐이거나 모두 똑같을 때만 고를 수 있다
                unknown = theirs.each_index.select { |slot| theirs[slot].nil? && Reenact.queue[slot]["job_class"] == step["job"] }
                raise Deviation, "큐에 그 작업이 없다: #{text}" if unknown.empty?
                raise Deviation, "setup이 남긴 #{step["job"]}이 여럿이고 서로 달라서 어느 것인지 알 수 없다" if unknown.map { |slot| Reenact.queue[slot]["arguments"] }.uniq.size > 1
                at = unknown.first
              end
              mirror = at
            end
            job = Reenact.queue[at]
            raise Deviation, "큐의 #{at + 1}번째가 #{step["job"]}이 아니라 #{job["job_class"]}이다" unless job["job_class"] == step["job"]
            theirs.delete_at(mirror)
            Reenact.queue.delete_at(at)
            wait = job["at"].to_f - Time.now.to_f
            $ahead += wait.ceil if wait.positive? # 예약된 작업은 그 시각이 된 뒤에 실행된다
            Current.reset
            ActiveJob::Base.execute(job.select { |key, _| key.is_a?(String) })
          end
        rescue Minitest::Assertion => failure
          raise Deviation, "마지막이 아닌 걸음에서 단언이 실패했다: #{failure.message.lines.first.strip}" unless last

          broken = "단언 실패: #{failure.message.lines.first(2).map(&:strip).join(" ")}" if verdict["kind"] == "action"
        ensure
          Current.reset
        end
        told["changes"].each do |change|
          next unless change["table"] == "큐"

          sign, text = change["details"][0], change["details"][2..]
          if sign == "+" then theirs << text
          elsif (gone = theirs.index(text)) then theirs.delete_at(gone)
          end
        end
        # (마지막 걸음 뒤에는 고를 작업이 없으니 큐를 견주지 않는다: 버그가 없는 앱에서는 마지막 걸음이 하는 일부터 다를 수 있다.)
        unless last || theirs.size == Reenact.queue.size && theirs.each_index.all? { |slot| theirs[slot].nil? || theirs[slot].start_with?("#{Reenact.queue[slot]["job_class"]}(") }
          raise Deviation, "#{index + 1}걸음 뒤의 큐가 Proven의 기록과 다르다(기록 #{theirs.size}개, 여기 #{Reenact.queue.size}개: #{Reenact.queue.map { |job| job["job_class"] }.join(", ")})"
        end
        if watched && last && broken.nil?
          proof.instance_variables.each { |name| (value = proof.instance_variable_get(name)).is_a?(ActiveRecord::Base) && proof.instance_variable_set(name, value.class.find(value.id)) }
          now = proof.instance_exec(&watched[1])
          broken = "걸음 전 #{was.inspect}, 뒤 #{now.inspect}" unless proof.instance_exec(was, now, &watched[2]) == true
        end
      end
      if verdict["kind"] == "always"
        _, block = world[:always].find { |text, _| text == verdict["description"] } || raise(Deviation, "증명에 없는 성질")
        proof.instance_variables.each { |name| (value = proof.instance_variable_get(name)).is_a?(ActiveRecord::Base) && proof.instance_variable_set(name, value.class.find(value.id)) }
        broken = "블록이 false" unless proof.instance_exec(&block) == true
      end
    rescue Deviation => deviation
      broken = nil
      puts "  !! #{deviation.message}"
    rescue StandardError => error # 걸음이 예외로 끝났다: Proven이 적은 실행은 그렇지 않았다
      broken = nil
      puts "  !! 예외로 끝났다: #{error.class}: #{error.message.lines.first&.strip}"
    ensure
      Current.reset
      Reenact.empty_database!
    end
    all_reproduced &&= !broken.nil?
    puts "  (작업 #{picked}개는 보고서가 가리킨 자리로 골랐다)" if picked.positive?
    puts broken ? "  => 재현됨: #{broken}" : "  => 재현 안 됨"
  end
end
puts JSON.generate(counterexamples: found, reproduced_without_proven: found.positive? && all_reproduced)
