# 심은 버그 04: Room::DestroyJob을 빠르게 한다고 메시지를 delete_all로 지움. 콜백이 돌지 않아 지운 말의 본문이 색인과 표에 남는다.
require_relative "support"
R = Reenact

R.scene("메시지가 있는 방을 지우고 작업을 실행한다") do
  R.account
  admin = R.user("admin", role: :administrator)
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin ])
  room.messages.create!(creator: admin, body: "word1", client_message_id: "m1", imported: true)
  room.destroy_later
  R.work("Room::DestroyJob")

  indexed = R.db.select_rows("SELECT rowid, body FROM message_search_index")
  texts = ActionText::RichText.where(record_type: "Message").map { |text| text.body.to_plain_text }
  puts "        메시지 #{Message.count}개, 방 #{Room.count}개, 색인 #{indexed.inspect}, 본문 #{texts.inspect}"
  [ ("지운 말이 검색 색인에 남았다: #{indexed.inspect}" if indexed.any?), ("지운 말의 본문이 남았다: #{texts.inspect}" if texts.any?) ]
end
R.finish
