# 같은 앱, 폴더를 1초 넘게 떨어뜨려 만드는 세계: id에 담긴 초가 다르므로 만든 순서가 id의 순서다.
class FolderNewestApartProof < Proven::Proof
  opaque_tokens

  action(:add) do
    travel 1.second
    Folder.create!(name: "Folder #{Folder.count + 1}")
  end

  bound("폴더는 둘까지") { Folder.count <= 2 }

  always("가장 나중에 만든 폴더가 맨 뒤에 온다") { Folder.none? || Folder.newest.name == "Folder #{Folder.count}" }
end
