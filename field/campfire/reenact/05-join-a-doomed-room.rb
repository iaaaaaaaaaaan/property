# 심은 버그 05: 열린 방을 지울 때 먼저 닫지 않음. 작업이 실행되기 전에 가입한 사람이 지운 방에 들어간다.
require_relative "support"
R = Reenact

R.scene("열린 방을 지우고, 작업이 실행되기 전에 새 사람이 가입한다") do
  account = R.account
  admin = R.user("admin", role: :administrator)
  room = Rooms::Open.create!(name: "All Talk", creator: admin)
  room.messages.create!(creator: admin, body: "please forget this", client_message_id: "m1")
  R.browser(admin).delete "/rooms/#{room.id}"

  newbie = R.browser
  newbie.post "/join/#{account.join_code}", params: { user: { name: "newbie", email_address: "newbie@example.com", password: R::PASSWORD } }
  members = Membership.where(room_id: room.id).joins(:user).pluck("users.name")
  newbie.get "/rooms/#{room.id}"
  read = newbie.response.status == 200 && newbie.response.body.include?("please forget this")
  puts "        기다리는 작업 #{R.waiting.tally}; 지운 방의 구성원 #{members.inspect}; 새 사람이 지운 말을 읽는가: #{read}"
  [ ("지운 방에 #{members.join(", ")}이(가) 들어갔다" if members.any?), ("새 사람이 지운 방의 말을 읽는다" if read) ]
end
R.finish
