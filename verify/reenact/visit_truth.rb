# Proven 없이, 실제 시계로: 방문을 둘 적는다(사이에 1초 남짓 쉰다). 적기도 전에 알려진 것으로 남은 방문이 있는가?
require_relative "support"

Reenact.empty!(Visit)
Visit.record!("home")
sleep 1.2
Visit.record!("home")
Reenact.done(Visit.where(early: true).exists?)
