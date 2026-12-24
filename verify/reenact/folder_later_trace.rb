# Proven이 찾은 반례의 걸음(ask, 손님을 들이는 작업)을, Proven 없이 실제 앱에서 그대로 밟는다. 폴더의 id는 실행할 때마다 새로
# 뽑히므로 보고서에 적힌 값은 여기에 없다. 행동에는 보고서가 가리키는 자리의 값을 넣고, 작업은 보고서가 가리키는 자리에 id가 적힌
# 폴더를 받은 것을 큐에서 찾아 실행한다(큐에는 폴더의 주소가 적혀 있다).
require_relative "support"

Reenact.empty!(Folder, FolderGuest)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "손님은 폴더마다 한 번씩만 적힌다"
Folder.create!(name: "Home")
Folder.create!(name: "Vault")
Reenact.recipe.each do |step|
  if step["job"] then Reenact.work(step)
  elsif step.fetch("action") == "ask" then FolderInviteJob.perform_later(Folder.find(Reenact.given(step, "folder").unpack1("H*")), "mia")
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(FolderGuest.group(:folder_id, :name).count.values.any? { |count| count > 1 })
