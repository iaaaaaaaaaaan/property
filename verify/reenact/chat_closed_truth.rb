# Proven 없이, 실제 시계로: 방을 만들고, 1초 뒤에 닫고, 다시 1초 뒤에 글을 올린다. 닫은 뒤에 올라온 글이 있는가?
require_relative "support"

Reenact.empty!(ChatRoom, ChatMessage)
ChatRoom.create!(joined_at: Time.current)
sleep 1
ChatRoom.first.close!
sleep 1
ChatRoom.first.post!("hi")
room = ChatRoom.first
Reenact.done(room.chat_messages.any? { |message| message.sent_at > room.closed_at })
