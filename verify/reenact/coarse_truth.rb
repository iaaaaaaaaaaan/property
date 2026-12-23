# Proven 없이, 실제 시계로: 알림 둘을 1초 넘게 띄워 보내면 나중에 보낸 것이 "가장 최근 알림"이다.
require_relative "support"

Reenact.empty!(Notice)
Notice.create!(text: "a", sent_at: Time.current)
sleep 1.1
second = Notice.create!(text: "b", sent_at: Time.current)
Reenact.done(Notice.latest != second)
