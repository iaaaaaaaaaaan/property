# Proven 없이: 링크를 만들고, 기다리는 작업이 있으면 실행하고, 두 번 연다. 쓰인 횟수가 1을 넘으면 깨진 것이다.
require_relative "support"

Reenact.empty!(ShareLink)
link = ShareLink.create!
ShareLink.open!(link.token)
queue = ActiveJob::Base.queue_adapter
queue.enqueued_jobs.dup.each { |job| Reenact.work("job" => job["job_class"], "arguments" => job["arguments"]) } if queue.respond_to?(:enqueued_jobs)
ShareLink.open!(link.token)
Reenact.done(ShareLink.where("uses > 1").any?)
