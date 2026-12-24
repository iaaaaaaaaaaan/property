# 방에 들어온 뒤에 쓴 글은 모두 읽을 수 있어야 한다. 앱은 글의 id(uuid_v7)에서 읽은 시각(밀리초까지)을 들어온 시각(마이크로초까지)과
# 견준다: 들어온 것과 같은 밀리초에 쓴 글만 읽지 못한다.
class ChatReadableProof < Proven::Proof
  opaque_tokens

  setup { ChatRoom.create!(joined_at: Time.current) }

  action(:post) { ChatRoom.first.post!("hi") }

  bound("글은 2개까지") { ChatMessage.count <= 2 }

  always("들어온 뒤에 쓴 글은 모두 읽을 수 있다") do
    ChatRoom.first.readable.size == ChatMessage.count
  end
end
