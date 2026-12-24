# 방마다 적힌 메시지 수(messages_count)는 데이터베이스의 트리거가 센다. 앱의 코드는 그 열을 쓰지 않는다.
class CountedRoomsProof < Proven::Proof
  setup { 2.times { ChatRoom.create! } }

  action(:post, room: ChatRoom) { |room:| room.chat_messages.create!(body: "hi") }
  action(:move, message: ChatMessage, room: ChatRoom) { |message:, room:| message.update!(chat_room: room) }
  action(:remove, message: ChatMessage) { |message:| message.destroy! }

  bound("메시지는 둘까지 쓴다") { ChatMessage.maximum(:id).to_i <= 2 }

  always("방마다 적힌 수가 그 방의 메시지 수와 같다") do
    ChatRoom.all.all? { |room| room.messages_count == room.chat_messages.count }
  end
  sometimes("메시지가 둘인 방이 있다") { ChatRoom.where(messages_count: 2).any? }
end
