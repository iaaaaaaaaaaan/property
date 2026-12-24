# 증명 파일의 블록을 Proven 없이 돌려 보는 작은 도구: 빈 DB에서 setup을 실행하고, 무작위로 고른 걸음을 이어 밟으며 성질을 확인한다.
# Proven::Proof라는 이름의 껍데기를 여기서 정의할 뿐, Proven의 코드는 한 줄도 로드하지 않는다(app의 Gemfile만 쓴다).
#   ./run.sh ../reenact/walk.rb ../proofs/X_proof.rb [산책 수] [걸음 수] [씨앗]
# 무작위 산책이므로 "안 깨졌다"는 아무것도 증명하지 않는다. 깨진 산책은 그 걸음들이 실제 앱에서 일어난다는 증거다.
require_relative "shell"

file, walks, length, seed = ARGV
walks, length, seed = (walks || 40).to_i, (length || 8).to_i, (seed || 1).to_i
load File.expand_path(file)
random = Random.new(seed)
verdict = Hash.new { |hash, key| hash[key] = [] }
seen = Hash.new(0)
taken = Hash.new(0)

values = lambda do |proof, domain, given|
  domain = proof.instance_exec(**given.slice(*domain.parameters.map(&:last)), &domain) if domain.is_a?(Proc)
  case domain
  when Class then domain.order(:id).to_a
  when ActiveRecord::Relation then domain.spawn.reload.to_a
  else domain.to_a
  end
end
show = ->(value) { value.is_a?(ActiveRecord::Base) ? "#{value.class}##{value.id}" : value.inspect }

Proven::Proof.proofs.each do |klass|
  d = klass.d
  walks.times do |number|
    Reenact.empty!
    proof = klass.new
    path = []
    # 증명에서처럼, 앞 걸음에서 이어지는 레코드는 다시 읽는다.
    fresh = lambda do
      proof.instance_variables.each do |name|
        value = proof.instance_variable_get(name)
        proof.instance_variable_set(name, value.class.base_class.unscoped.find_by(id: value.id)) if value.is_a?(ApplicationRecord)
      end
      Current.reset
    end
    d[:setup].each { |block| proof.instance_exec(&block) }
    length.times do
      fresh.call
      offers = d[:action].flat_map do |name, domains, block|
        domains.reduce([ {} ]) { |rows, (key, domain)| rows.flat_map { |row| values.call(proof, domain, row).map { |value| row.merge(key => value) } } }.map { |args| [ name, args, block ] }
      end
      kinds = offers.group_by(&:first).values + (Reenact.queue.enqueued_jobs.any? ? [ :job ] * 2 : [])
      kind = kinds.sample(random: random)
      was = d[:step].map { |_, watch, _| proof.instance_exec(&watch) }
      begin
        if kind == :job
          entry = Reenact.queue.enqueued_jobs.sample(random: random)
          Reenact.queue.enqueued_jobs.delete(entry)
          path << "(작업) #{entry["job_class"]}"
          taken["(작업) #{entry["job_class"]}"] += 1
          ActiveJob::Base.execute(entry.select { |key, _| key.is_a?(String) })
        else
          name, args, block = kind.sample(random: random)
          path << "#{name}(#{args.map { |key, value| "#{key}: #{show.call(value)}" }.join(", ")})"
          taken[name] += 1
          proof.instance_exec(**args, &block)
        end
      rescue Minitest::Assertion => error
        verdict["단언: #{path.last[/\A[^(]+/]}"] << [ path.dup, error.message.lines.first(3).join.strip ]
        break
      rescue StandardError => error
        verdict["예외: #{path.last[/\A[^(]+|\A\(작업\) \S+/]} #{error.class}"] << [ path.dup, "#{error.message.lines.first.to_s.strip} #{error.backtrace.grep(/campfire/).first}" ]
        break
      end
      fresh.call
      break unless d[:bound].all? { |_, block| proof.instance_exec(&block) }
      d[:step].each_with_index do |(name, watch, block), index|
        now = proof.instance_exec(&watch)
        verdict["걸음마다: #{name}"] << [ path.dup, "#{was[index]} → #{now}" ] unless proof.instance_exec(was[index], now, &block) == true
      end
      d[:always].each { |name, block| verdict["언제나: #{name}"] << [ path.dup, "false" ] unless proof.instance_exec(&block) == true }
      d[:sometimes].each { |name, block| seen[name] += 1 if proof.instance_exec(&block) == true }
    ensure
      proof.reset!
    end
    proof.travel_back
  end

  puts "#{klass}: 산책 #{walks}개, 길이 #{length}까지, 씨앗 #{seed}"
  puts "  걸음: #{taken.map { |name, count| "#{name} #{count}" }.join(", ")}"
  d[:always].each { |name, _| puts "  언제나      #{verdict.key?("언제나: #{name}") ? "깨짐   " : "안 깨짐"}  #{name}" }
  d[:step].each { |name, _, _| puts "  걸음마다    #{verdict.key?("걸음마다: #{name}") ? "깨짐   " : "안 깨짐"}  #{name}" }
  d[:sometimes].each { |name, _| puts "  언젠가      #{seen[name].zero? ? "못 봄  " : "봄     "}  #{name} (#{seen[name]})" }
  verdict.each do |name, cases|
    path, message = cases.min_by { |steps, _| steps.size }
    puts "  #{name} — #{cases.size}번. 가장 짧은 것:"
    path.each.with_index(1) { |step, index| puts "      #{index}. #{step}" }
    puts "      => #{message}"
  end
end
Reenact.empty!
