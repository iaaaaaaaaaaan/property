# chat_closed_proof.rb와 같은 세계에, 아무 때나 밟을 수 있는 '1초만 보내는 걸음'을 더했다. 걸음 사이에 초가 흐르는 실행을
# 탐색이 직접 본다: 그 세계의 id에는 만든 초가 담긴다.
class ChatClosedWaitingProof < Proven::Proof
  opaque_tokens

  setup do
    @start = Time.current
    ChatRoom.create!(joined_at: Time.current)
  end

  action(:close) { ChatRoom.first.close! }
  action(:post) { ChatRoom.first.post!("hi") }
  action(:wait) { travel 1.second }

  bound("글은 2개까지") { ChatMessage.count <= 2 }
  bound("2초까지만") { Time.current < @start + 2 }

  always("기다리는 걸음이 있는 세계에서도, 닫은 뒤에 올라온 글은 없다") do
    room = ChatRoom.first
    room.closed_at.nil? || room.chat_messages.none? { |message| message.sent_at > room.closed_at }
  end
end
