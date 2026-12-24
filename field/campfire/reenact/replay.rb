# Proven이 --json으로 적은 반례의 걸음(recipe)을 Proven 없이 그대로 밟는다: 빈 DB → 증명의 setup → 걸음들 → 깨졌다고 한 그 성질.
#   ./run.sh ../reenact/replay.rb ../logs/phase2-X.json
require_relative "shell"

report = JSON.parse(File.read(ARGV.fetch(0)))
all_reproduced = true
found = 0
report["proofs"].each do |judged|
  load judged["file"]
  klass = Proven::Proof.proofs.last
  d = klass.d
  judged["verdicts"].select { |verdict| verdict["status"] == "refuted" }.each do |verdict|
    found += 1
    Reenact.empty!
    proof = klass.new
    fresh = lambda do
      proof.instance_variables.each do |name|
        value = proof.instance_variable_get(name)
        proof.instance_variable_set(name, value.class.base_class.unscoped.find_by(id: value.id)) if value.is_a?(ApplicationRecord)
      end
      Current.reset
    end
    d[:setup].each { |block| proof.instance_exec(&block) }
    broken = nil
    steps = verdict["trace"]["recipe"].zip(verdict["trace"]["steps"])
    puts "#{verdict["description"]}  (#{verdict["location"].sub(/.*campfire\//, "")})"
    steps.each_with_index do |(recipe, step), index|
      fresh.call
      watched = d[:step].find { |name, _, _| name == verdict["description"] }
      was = proof.instance_exec(&watched[1]) if watched
      puts "  #{index + 1}. #{step["step"]}"
      begin
        if recipe["action"]
          _, domains, block = d[:action].find { |name, _, _| name.to_s == recipe["action"] } || raise("행동이 없다: #{recipe}")
          args = recipe["args"].to_h do |key, value|
            if value.is_a?(Hash) && value.key?("record") then value = value["record"].constantize.find(value["id"])
            elsif value.is_a?(Hash) && value.key?("duration") then value = value["duration"]["value"].seconds
            elsif value.is_a?(Hash) then raise "모르는 인자: #{value}"
            end
            [ key.to_sym, value ]
          end
          proof.instance_exec(**args, &block)
        else
          job = Reenact.queue.enqueued_jobs.find { |entry| entry["job_class"] == recipe["job"] && entry["arguments"] == recipe["arguments"] } || raise("큐에 없다: #{recipe}")
          Reenact.queue.enqueued_jobs.delete(job)
          ActiveJob::Base.execute(job.select { |name, _| name.is_a?(String) })
        end
      rescue Minitest::Assertion => error
        broken = "단언 실패: #{error.message.lines.first(3).map(&:strip).join(" ")}"
      end
      fresh.call
      if watched && broken.nil? && index == steps.size - 1
        now = proof.instance_exec(&watched[1])
        broken = "걸음 전 #{was}, 뒤 #{now}" unless proof.instance_exec(was, now, &watched[2]) == true
      end
    end
    if (always = d[:always].find { |name, _| name == verdict["description"] })
      broken = "블록이 false" unless proof.instance_exec(&always[1]) == true
    end
    proof.reset!
    proof.travel_back
    all_reproduced &&= !broken.nil?
    puts broken ? "  => 재현됨: #{broken}" : "  => 재현 안 됨"
  end
end
Reenact.empty!
puts JSON.generate(counterexamples: found, reproduced_without_proven: found.positive? && all_reproduced)
