# Proven 없이, 빈 테스트 DB에서, 실제 시계로: alice가 좌석을 맡고, 맡은 것이 풀릴 때까지 정말로 기다린 뒤 bob이 맡고, 둘 다 확정한다.
# 한 좌석이 두 사람에게 확정되면 안 된다.
require_relative "support"

Reenact.empty!(Hold)
Hold.take("A1", "alice")
sleep 1.1
Hold.take("A1", "bob")
Hold.order(:id).each(&:confirm!)
Reenact.done(Hold.where(seat: "A1", confirmed: true).count > 1)
