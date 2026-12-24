# Proven 없이, 실제 시계로: 폴더를 만들어 손님을 들이고, 폴더를 하나 더 만든 뒤 두 폴더에 같은 손님을 한 번씩 더 들인다.
# 한 폴더에 두 번 적힌 손님이 있는가? (이름이 겹치는 폴더는 없다.)
require_relative "support"

Reenact.empty!(Folder, FolderGuest)
home = Folder.create!(name: "Home")
home.invite!("mia")
other = Folder.create!(name: "Folder 2")
Folder.find(other.id).invite!("mia")
Folder.find(home.id).invite!("mia")
abort "폴더의 이름이 겹칩니다" unless Folder.distinct.count(:name) == Folder.count
Reenact.done(FolderGuest.group(:folder_id, :name).count.values.any? { |count| count > 1 })
