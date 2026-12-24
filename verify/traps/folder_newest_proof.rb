# "id가 가장 큰 폴더가 가장 나중에 만든 폴더다"에 기대는 앱(uuid_v7). 실제 앱에서는 1밀리초 넘게 떨어져 만든 폴더들에 대해 참이다.
# Proven의 세계에서 id에 담기는 것은 그 세계의 초까지다: 같은 초에 만든 두 폴더의 앞뒤는 무작위 부분이 정한다.
class FolderNewestProof < Proven::Proof
  opaque_tokens

  action(:add) { Folder.create!(name: "Folder #{Folder.count + 1}") }

  bound("폴더는 둘까지") { Folder.count <= 2 }

  always("가장 나중에 만든 폴더가 맨 뒤에 온다") { Folder.none? || Folder.newest.name == "Folder #{Folder.count}" }
end
