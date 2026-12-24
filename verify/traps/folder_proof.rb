# 폴더의 id는 만든 시각을 앞에 담은 UUID(uuid_v7)이고, 표에는 16바이트로 적고 앱에는 32글자로 내준다.
# 손님을 들이는 걸음은 폴더(레코드)를 받는다. 처음부터 폴더가 둘이다: 어느 폴더의 걸음인지는 행에 적힌 id로만 알 수 있다.
class FolderProof < Proven::Proof
  opaque_tokens

  setup do
    Folder.create!(name: "Home").invite!("mia")
    Folder.create!(name: "Vault")
  end

  action(:add) { Folder.create!(name: "Folder #{Folder.count + 1}") }
  action(:invite, folder: Folder) { |folder:| folder.invite!("mia") }

  bound("폴더는 셋까지") { Folder.count <= 3 }

  always("손님은 폴더마다 한 번씩만 적힌다") { FolderGuest.group(:folder_id, :name).count.values.all?(1) }
end
