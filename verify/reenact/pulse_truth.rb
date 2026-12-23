# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 작업자가 3초를 정말로 일하고 신호를 보낸 뒤 감독자가 살핀다. 두 번 한다.
# 방금 신호를 보낸 작업자를 다시 띄우면 안 된다.
require_relative "support"

Reenact.empty!(Worker)
Worker.create!(name: "w")
2.times do
  sleep 3
  Worker.first.beat!
  Worker.supervise!
end
Reenact.done(Worker.sum(:restarts).positive?)
