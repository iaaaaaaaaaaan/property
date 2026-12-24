# 곧바로 알릴 알림은 때를 "now"라는 글자로 적는다. 때가 됐는지는 SQLite의 날짜 함수가 가린다(datetime(due)).
class ReminderProof < Proven::Proof
  action(:remind) { Reminder.create!(due: "now") }

  bound("알림은 둘까지") { Reminder.count <= 2 }

  always("'지금'이라고 적은 알림은 언제나 때가 된 알림이다") { Reminder.due.count == Reminder.count }
end
