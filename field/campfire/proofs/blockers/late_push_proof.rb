# 막는 것 3: 예외로 끝나는 작업. 메시지가 지워진 뒤에 실행된 Room::PushMessageJob은 DeserializationError로 끝난다(discard_on이 없다).
class LatePushProof < Proven::Proof
  setup do
    Account.create!(name: "Campfire", settings: { email_notifications: false }).update!(join_code: "AAAA-BBBB-CCCC")
    @admin = User.create!(name: "admin", email_address: "admin@example.com")
    @room = Rooms::Closed.create!(name: "Designers", creator: @admin)
  end
  action(:speak) { @room.messages.create!(creator: @admin, body: "word", client_message_id: "m") if Message.none? && @room.messages_count.zero? && pending_jobs.none? }
  action(:delete) { Message.first&.destroy }
  always("수가 맞는다") { @room.reload.messages_count == Message.count }
end
