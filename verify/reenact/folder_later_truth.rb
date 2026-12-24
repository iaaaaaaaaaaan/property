# Proven 없이, 실제 시계로: 폴더 둘을 만들고, 한 폴더에 같은 손님을 들이는 작업을 두 번 맡겨 워커가 하듯 하나씩 실행한다.
# 한 폴더에 두 번 적힌 손님이 있는가?
require_relative "support"

Reenact.empty!(Folder, FolderGuest)
home = Folder.create!(name: "Home")
Folder.create!(name: "Vault")
2.times do
  FolderInviteJob.perform_later(home, "mia")
  entry = ActiveJob::Base.queue_adapter.enqueued_jobs.shift
  ActiveJob::Base.execute(entry.select { |key, _| key.is_a?(String) })
end
Reenact.done(FolderGuest.group(:folder_id, :name).count.values.any? { |count| count > 1 })
