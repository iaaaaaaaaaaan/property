# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 영수증을 곧바로 이어서 두 장 끊는다(앱이 정말로 1초를 쉰다). 세 번 해 본다.
# 번호가 겹치면 안 된다.
require_relative "support"

Reenact.empty!(Receipt)
collided = 3.times.any? do
  Receipt.delete_all
  2.times { Receipt.issue!(10) }
  Receipt.count != Receipt.distinct.count(:number)
end
Reenact.done(collided)
