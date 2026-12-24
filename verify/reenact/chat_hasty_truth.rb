# Proven 없이, 실제 시계로: 글을 올리고, 5밀리초 뒤에 하나 더 올린다. 앞 글의 뒤를 1초 안에 따라온 글이 있는가?
require_relative "support"

Reenact.empty!(ChatRoom, ChatMessage)
ChatRoom.create!(joined_at: Time.current)
ChatRoom.first.post!("hi")
sleep 0.005
ChatRoom.first.post!("hi")
Reenact.done(ChatRoom.first.hasty.positive?)
