# Proven이 찾은 반례의 걸음(close, post)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로 걸음마다 그 앞에서 기다린다: 1초(manner), 또는 1밀리초쯤(pauses).
require_relative "support"

known = ["닫은 뒤에 올라온 글은 없다", "글은 모두 같은 초에 올라왔다", "다른 글의 뒤를 1초 안에 따라온 글은 없다"]
abort "모르는 성질: #{Reenact.property}" unless known.include?(Reenact.property)
Reenact.empty!(ChatRoom, ChatMessage)
# 닫은 뒤에 올라온 글은 1밀리초만 지나도 보이고, 다른 초에 올라온 글은 1초가 지나야 보이고, 뒤를 따라온 글은 1초가 지나면 안 보인다.
near = Reenact.trace["pauses"] && Reenact.manner["kind"] != "apart"
apart = Reenact.manner["kind"] == "apart"
abort "걸음 사이에 시간을 두고 찾은 반례가 아닙니다" unless near || apart
abort "걸음마다 1초를 두고 찾은 반례가 아닙니다" if Reenact.property == known[1] && !apart
abort "걸음 사이에 1밀리초쯤을 두고 찾은 반례가 아닙니다" if Reenact.property == known[2] && !near
Reenact.start
ChatRoom.create!(joined_at: Time.current)
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "close" then ChatRoom.first.close!
  when "post" then ChatRoom.first.post!("hi")
  else abort "모르는 행동: #{step["action"]}"
  end
end
room = ChatRoom.first
violated =
  case known.index(Reenact.property)
  when 0 then !room.closed_at.nil? && room.chat_messages.any? { |message| message.sent_at > room.closed_at }
  when 1 then room.bursts > 1
  else room.hasty.positive?
  end
Reenact.done(violated)
