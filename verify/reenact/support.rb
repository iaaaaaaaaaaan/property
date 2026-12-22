# 재현 스크립트들이 함께 쓰는 것. Proven은 전혀 쓰지 않는다.
#   bin/rails runner -e test <스크립트> <trace.json> <깨졌다는 성질>
require "json"

module Reenact
  module_function

  def recipe
    @recipe ||= JSON.parse(File.read(ARGV.fetch(0))).fetch("recipe")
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
