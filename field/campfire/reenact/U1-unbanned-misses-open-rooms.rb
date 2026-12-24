# 심은 버그가 아니다. 고치지 않은 once-campfire에서: 차단된 동안 열린 방은, 차단이 풀려도 그 사람에게 열리지 않는다.
require_relative "support"
R = Reenact

R.scene("차단 → 열린 방 만들기 → 해제") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  Rooms::Open.create!(name: "All Talk", creator: admin)
  browser = R.browser(admin)
  browser.post "/users/#{jz.id}/ban"
  browser.post "/rooms/opens", params: { room: { name: "Announcements" } }
  browser.delete "/users/#{jz.id}/ban"
  newbie = R.user("newbie")

  missing = Rooms::Open.order(:id).reject { |room| room.users.include?(jz) }.map(&:name)
  puts "        jz: #{jz.reload.status}, 구성원인 방 #{jz.rooms.pluck(:name).inspect}; 나중에 가입한 newbie의 방 #{newbie.rooms.pluck(:name).inspect}"
  ("활성 사용자 jz가 열린 방 #{missing.inspect}의 구성원이 아니다" if missing.any?)
end
R.finish
