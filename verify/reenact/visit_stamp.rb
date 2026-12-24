# Proven 없이 실제 앱에 묻는다: 방문을 적으면 앱의 구독자가 그 이벤트를 받는가(이 Rails에 이벤트 리포터가 있는가)?
require_relative "support"

Reenact.empty!(Visit)
Reenact.done(Visit.record!("home").reload.announced)
