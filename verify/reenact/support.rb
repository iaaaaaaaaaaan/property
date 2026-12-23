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

  # 걸음마다 그 앞에서 부른다. 반례가 '걸음과 걸음 사이에 시간이 흘러야' 나타나는 것이면(보고서의 pauses),
  # Proven이 그 반례를 찾을 때 둔 시간만큼 실제로 기다린다. 그렇지 않은 반례에서는 아무것도 하지 않는다.
  def pause
    pauses = trace["pauses"] or return
    sleep(pauses.first.fetch("gap") / 1_000_000.0)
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
