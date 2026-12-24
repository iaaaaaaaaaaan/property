# Proven이 찾은 반례의 걸음을, Proven 없이 실제 앱에서 그대로 밟는다. 폴더의 id는 실행할 때마다 새로 뽑히므로 보고서에 적힌 값은
# 여기에 없다: 보고서가 가리키는 자리(folders 표 몇 번째 행의 id)에 이 실행에서 생긴 값(16바이트)을 읽어, 앱이 내주는 꼴(32글자)로 쓴다.
require_relative "support"

Reenact.empty!(Folder, FolderGuest)
Folder.create!(name: "Home").invite!("mia")
Folder.create!(name: "Vault")
folder = ->(step) { Folder.find(Reenact.given(step, "folder").unpack1("H*")) }
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "add" then Folder.create!(name: "Folder #{Folder.count + 1}")
  when "invite" then folder.call(step).invite!("mia")
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(FolderGuest.group(:folder_id, :name).count.values.any? { |count| count > 1 })
