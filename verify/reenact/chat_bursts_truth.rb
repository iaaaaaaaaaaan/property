# Proven 없이, 실제 시계로: 글을 올리고, 1초 남짓 뒤에 하나 더 올린다. 글이 올라온 초가 둘 이상인가?
require_relative "support"

Reenact.empty!(ChatRoom, ChatMessage)
ChatRoom.create!(joined_at: Time.current)
ChatRoom.first.post!("hi")
sleep 1.1
ChatRoom.first.post!("hi")
Reenact.done(ChatRoom.first.bursts > 1)
