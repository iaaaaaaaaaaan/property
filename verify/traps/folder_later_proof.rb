# 폴더에 손님을 들이는 일을 나중에 도는 작업에 맡긴다. 작업은 폴더(레코드)를 받는다: 큐에는 그 폴더의 id가 든 주소(GlobalID)가
# 적히고, 그 id는 실행할 때마다 새로 뽑힌다(uuid_v7). 어느 폴더의 작업인지는 그 주소 속의 id로만 알 수 있다.
class FolderLaterProof < Proven::Proof
  opaque_tokens

  setup do
    Folder.create!(name: "Home")
    Folder.create!(name: "Vault")
  end

  action(:ask, folder: Folder) { |folder:| FolderInviteJob.perform_later(folder, "mia") }

  bound("기다리는 초대는 둘까지") { pending_jobs.size <= 2 }
  bound("손님은 셋까지") { FolderGuest.count <= 3 }

  always("손님은 폴더마다 한 번씩만 적힌다") { FolderGuest.group(:folder_id, :name).count.values.all?(1) }
  sometimes("두 폴더 모두에 손님이 든다") { FolderGuest.distinct.count(:folder_id) == 2 }
end
