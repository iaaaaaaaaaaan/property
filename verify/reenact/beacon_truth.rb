# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 3초를 정말로 일하고 신호를 보낸 뒤 감독자가 살핀다. 두 번 한다.
# 방금 신호를 보낸 것을 다시 띄우면 안 된다.
require_relative "support"

Reenact.empty!(Beacon)
Beacon.create!(name: "b")
2.times do
  sleep 3
  Beacon.first.beat!
  Beacon.supervise!
end
Reenact.done(Beacon.sum(:restarts).positive?)
