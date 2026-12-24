# Proven 없이, 실제 시계로: 방에 들어오고 5밀리초 뒤에 글을 올린다. 스무 번 해서, 읽을 수 없는 글이 한 번이라도 있는가?
require_relative "support"

Reenact.empty!(ChatRoom, ChatMessage)
lost = 20.times.count do
  ChatMessage.delete_all
  ChatRoom.delete_all
  ChatRoom.create!(joined_at: Time.current)
  sleep 0.005
  ChatRoom.first.post!("hi")
  ChatRoom.first.readable.size != ChatMessage.count
end
Reenact.done(lost.positive?)
