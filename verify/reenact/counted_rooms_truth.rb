# Proven 없이: 방 둘을 만들고, 첫 방에 메시지를 둘 쓰고, 하나를 둘째 방으로 옮긴다. 방마다 적힌 수가 메시지 수와 다른가?
require_relative "support"

Reenact.empty!(ChatRoom, ChatMessage)
first, second = Array.new(2) { ChatRoom.create! }
message = first.chat_messages.create!(body: "hi")
first.chat_messages.create!(body: "hi")
message.update!(chat_room: second)
Reenact.done(ChatRoom.all.any? { |room| room.messages_count != room.chat_messages.count })
