# Proven 없이, 실제 시계로: 곧바로 알릴 알림을 둘 만든다(사이에 1초 남짓 쉰다). 때가 되지 않은 것으로 나오는 알림이 있는가?
require_relative "support"

Reenact.empty!(Reminder)
Reminder.create!(due: "now")
sleep 1.2
Reminder.create!(due: "now")
sleep 1.2
Reenact.done(Reminder.due.count != Reminder.count)
