# 참이 아닌 성질: 글은 모두 같은 초에 올라왔다. 앱은 글의 id(uuid_v7)에서 읽은 시각으로 글을 초마다 묶는다. 탐색은 모든 걸음을
# 같은 1초 안에 실행하고 id에도 그 초를 담으므로, 탐색만 보면 언제나 한 묶음이다.
class ChatBurstsProof < Proven::Proof
  opaque_tokens

  setup { ChatRoom.create!(joined_at: Time.current) }

  action(:post) { ChatRoom.first.post!("hi") }

  bound("글은 3개까지") { ChatMessage.count <= 3 }

  always("글은 모두 같은 초에 올라왔다") { ChatRoom.first.bursts <= 1 }
end
