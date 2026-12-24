# 참이 아닌 성질: 다른 글의 뒤를 1초 안에 따라온 글은 없다. 앱은 글의 id(uuid_v7)에서 읽은 시각으로 "앞 글보다 나중이고, 1초가
# 지나기 전"인 글을 센다. 탐색에서는 두 글의 id에 같은 시각이 담겨 "나중"인 글이 없고, 걸음마다 1초를 두면 "1초가 지나기 전"인
# 글이 없다. 실제 앱에서 5밀리초 간격으로 올린 두 글은 언제나 그런 글이다.
class ChatHastyProof < Proven::Proof
  opaque_tokens

  setup { ChatRoom.create!(joined_at: Time.current) }

  action(:post) { ChatRoom.first.post!("hi") }

  bound("글은 2개까지") { ChatMessage.count <= 2 }

  always("다른 글의 뒤를 1초 안에 따라온 글은 없다") { ChatRoom.first.hasty.zero? }
end
