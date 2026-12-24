# 폴더를 만드는 걸음이 둘 이어지는 세계: 시각을 앞에 담은 id(uuid_v7)가 걸음마다 하나씩 생긴다.
class FolderMadeProof < Proven::Proof
  opaque_tokens

  action(:add) { Folder.create!(name: "Folder #{Folder.count + 1}") }

  bound("폴더는 둘까지") { Folder.count <= 2 }

  always("폴더의 이름은 겹치지 않는다") { Folder.distinct.count(:name) == Folder.count }
end
