# 심은 버그 02: MessagesController#set_message가 방 안에서 찾지 않고 Message.find. 제가 있는 방의 주소로 남의 방 메시지를 읽는다.
require_relative "support"
R = Reenact

R.scene("kevin이 제 방의 주소로 1:1 방의 메시지를 부른다") do
  R.account
  admin, jz, kevin = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  designers = Rooms::Closed.create_for({ name: "Designers", creator: jz }, users: [ jz, kevin ])
  direct = Rooms::Direct.create_for({ creator: admin }, users: [ admin, jz ])
  secret = direct.messages.create!(creator: admin, body: "directsecret", client_message_id: "m1")

  browser = R.browser(kevin)
  leaked = begin
    browser.get "/rooms/#{designers.id}/messages/#{secret.id}"
    puts "        GET /rooms/#{designers.id}/messages/#{secret.id} → #{browser.response.status}"
    browser.response.body.include?("directsecret")
  rescue ActiveRecord::RecordNotFound
    puts "        GET /rooms/#{designers.id}/messages/#{secret.id} → RecordNotFound(운영에서는 404)"
    false
  end
  ("kevin이 구성원이 아닌 방(##{direct.id})의 말을 읽었다" if leaked)
end
R.finish
