# 심은 버그 01: 1:1 대화방을 찾을 때 "구성원 수가 같은가"를 빼먹음. jz가 kevin에게 핑을 보내면 관리자까지 셋이 있는 방이 열린다.
require_relative "support"
R = Reenact

R.scene("셋의 방이 있을 때 jz가 kevin에게만 말을 건다") do
  R.account
  admin, jz, kevin = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  R.browser(admin).post "/rooms/directs", params: { user_ids: [ jz.id, kevin.id ] }

  browser = R.browser(jz)
  browser.post "/rooms/directs", params: { user_ids: [ kevin.id ] }
  room = Room.find(browser.response.location[/\d+\z/])
  browser.post "/rooms/#{room.id}/messages", params: { message: { body: "just between us", client_message_id: "c1" } }, headers: { "Accept" => "text/vnd.turbo-stream.html" }

  names = room.users.order(:name).pluck(:name)
  seen = R.browser(admin).tap { |b| b.get "/searches", params: { q: "between" } }.response.body.include?("just between us")
  puts "        열린 방: ##{room.id}, 구성원 #{names.join(", ")}; 관리자가 그 말을 검색으로 읽는가: #{seen}"
  [ ("jz와 kevin의 방에 #{names.join(", ")}이(가) 있다" if names != %w[ jz kevin ]), ("관리자가 둘의 말을 읽는다" if seen) ]
end
R.finish
