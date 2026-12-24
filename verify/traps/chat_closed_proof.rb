# 방을 닫은 뒤에 올라온 글은 없어야 한다. 글을 올린 시각은 글의 id(uuid_v7)에서 읽는다: 앞의 열두 자리가 밀리초다.
class ChatClosedProof < Proven::Proof
  opaque_tokens

  setup { ChatRoom.create!(joined_at: Time.current) }

  action(:close) { ChatRoom.first.close! }
  action(:post) { ChatRoom.first.post!("hi") }

  bound("글은 2개까지") { ChatMessage.count <= 2 }

  always("닫은 뒤에 올라온 글은 없다") do
    room = ChatRoom.first
    room.closed_at.nil? || room.chat_messages.none? { |message| message.sent_at > room.closed_at }
  end
end
