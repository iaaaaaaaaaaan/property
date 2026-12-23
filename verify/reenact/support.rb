# 재현 스크립트들이 함께 쓰는 것. Proven은 전혀 쓰지 않는다.
#   bin/rails runner -e test <스크립트> <trace.json> <깨졌다는 성질>
require "json"

module Reenact
  module_function

  def trace
    @trace ||= JSON.parse(File.read(ARGV.fetch(0)))
  end

  def recipe
    trace.fetch("recipe")
  end

  # 걸음마다 그 앞에서 부른다. 반례가 '걸음과 걸음 사이에 시간이 흘러야' 나타나는 것이면(보고서의 pauses, 또는
  # 걸음마다 1초를 두었다는 manner), Proven이 그 반례를 찾을 때 둔 시간만큼 실제로 기다린다. 그렇지 않은 반례에서는
  # 아무것도 하지 않는다.
  def pause
    if (pauses = trace["pauses"]) then sleep(pauses.first.fetch("gap") / 1_000_000.0)
    elsif manner["kind"] == "apart" then sleep(manner.fetch("amount"))
    end
  end

  # 반례를 어떤 식으로 실행해 찾았는지(보고서의 manner). 없으면 빈 해시.
  def manner
    trace["manner"] || {}
  end

  # 첫 줄(setup)보다 먼저 부른다. 반례가 '언제 시작하느냐'에 달린 것이면 실제 시계가 그런 때가 되기를 기다린다:
  # 초의 뒷부분에서 시작한 실행(late)이면 실제 시계의 초 아래가 그만큼 지났을 때까지, 시계를 어느 초에 맞추고
  # 시작한 실행(starts_at)이면 실제 시계의 초가 그 초가 될 때까지(분 안의 몇 초인지만 맞춘다).
  def start
    if manner["kind"] == "late"
      sleep 0.005 until (Time.now.to_f % 1).between?(manner.fetch("amount") / 1_000_000.0, 0.9)
    elsif manner["starts_at"]
      second = Time.iso8601(manner["starts_at"]).sec
      sleep 0.005 until Time.now.sec == second && Time.now.usec < 200_000
    end
  end

  # 같은 초 안에서만 나타나는 반례(보고서의 apart: false)를 밟기 전에: 실제 시계가 초의 앞부분에 올 때까지 기다린다.
  def early_in_a_second
    sleep 0.005 until Time.now.usec < 300_000
  end

  # 보고서에 적힌 시각 인자({"time": 나노초, "offset" 또는 "zone": ...})를 Time으로.
  def time(encoded)
    seconds, nanoseconds = encoded.fetch("time").divmod(1_000_000_000)
    Time.at(seconds, nanoseconds, :nsec).utc
  end

  def property
    ARGV.fetch(1)
  end

  def empty!(*models)
    abort "DB가 비어 있지 않습니다" unless models.all? { |model| model.unscoped.count.zero? }
  end

  # 큐에서 기다리는 작업 하나를, 워커가 하듯이 꺼내 실행한다.
  def work(step)
    queue = ActiveJob::Base.queue_adapter
    entry = queue.enqueued_jobs.find { |job| job["job_class"] == step.fetch("job") && job["arguments"] == step.fetch("arguments") }
    abort "큐에 그런 작업이 없습니다: #{step.inspect}" unless entry
    queue.enqueued_jobs.delete(entry)
    ActiveJob::Base.execute(entry.select { |key, _| key.is_a?(String) })
  end

  # 큐에서 기다리는 그 종류의 작업 수.
  def waiting(job_class)
    ActiveJob::Base.queue_adapter.enqueued_jobs.count { |job| job["job_class"] == job_class }
  end

  def done(violated)
    puts JSON.generate(violated: violated ? true : false)
  end
end
