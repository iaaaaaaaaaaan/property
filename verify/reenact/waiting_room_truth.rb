# Proven 없이, 빈 테스트 DB에서: 두 사람이 1초 남짓 간격으로 오고, 다음 사람을 부른다. 먼저 온 사람이 불려야 한다.
require_relative "support"

Reenact.empty!(Patient)
Patient.arrive!
sleep 1.1
Patient.arrive!
sleep 1.1
Patient.call_next!
called = Patient.where(status: "called").maximum(:id).to_i
Reenact.done(Patient.where(status: "waiting").where("id < ?", called).exists?)
