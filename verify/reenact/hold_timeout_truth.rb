# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 자리를 맡고, 확정을 두 번 시도한다(결제는 오지 않는다: 시도마다 2초를 정말로 기다린다).
# 1분이 안 된 자리는 풀리면 안 된다.
require_relative "support"

Reenact.empty!(Hold)
Hold.take!
2.times { Hold.first&.confirm! }
Reenact.done(!Hold.exists?)
