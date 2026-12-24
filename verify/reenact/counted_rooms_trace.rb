# Proven이 찾은 반례의 걸음을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(ChatRoom, ChatMessage)
2.times { ChatRoom.create! }
Reenact.recipe.each do |step|
  args = step.fetch("args")
  case step.fetch("action")
  when "post" then ChatRoom.find(args.fetch("room").fetch("id")).chat_messages.create!(body: "hi")
  when "move" then ChatMessage.find(args.fetch("message").fetch("id")).update!(chat_room: ChatRoom.find(args.fetch("room").fetch("id")))
  when "remove" then ChatMessage.find(args.fetch("message").fetch("id")).destroy!
  else abort "모르는 행동: #{step["action"]}"
  end
end
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "방마다 적힌 수가 그 방의 메시지 수와 같다"
Reenact.done(ChatRoom.all.any? { |room| room.messages_count != room.chat_messages.count })
