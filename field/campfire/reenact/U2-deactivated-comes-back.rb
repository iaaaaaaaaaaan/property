# 심은 버그가 아니다. 고치지 않은 once-campfire에서: 탈퇴시킨 계정에 (사라지기 전의 단추로) 차단·해제 요청이 오면 계정이 되살아난다.
require_relative "support"
R = Reenact

R.scene("탈퇴 → 해제 요청") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  browser = R.browser(admin)
  browser.delete "/account/users/#{jz.id}"
  states = [ jz.reload.status ]
  browser.delete "/users/#{jz.id}/ban"
  states << jz.reload.status
  puts "        #{states.join(" → ")} (응답 #{browser.response.status}), 메일 주소 #{jz.email_address}"
  ("탈퇴한 계정이 활성이 되었다" if jz.active?)
end

R.scene("탈퇴 → 차단 요청 → 작업") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Open.create!(name: "All Talk", creator: admin)
  room.messages.create!(creator: jz, body: "history", client_message_id: "m1", imported: true)
  browser = R.browser(admin)
  browser.delete "/account/users/#{jz.id}"
  browser.post "/users/#{jz.id}/ban"
  R.work_all
  puts "        #{jz.reload.status}, 남은 메시지 #{Message.count}개, 그 뒤 화면에는 Remove ban 단추: #{browser.tap { |b| b.get "/users/#{jz.id}" }.response.body.include?("Remove ban")}"
  ("탈퇴한 계정이 차단 상태로 바뀌고 그 사람의 메시지가 지워졌다" if jz.banned?)
end
R.finish
