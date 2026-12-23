# Proven 없이, 빈 테스트 DB에서: 결제 단추를 0.1초 간격으로 두 번 누른다 - 10초 구간이 바뀌는 곳의 바로 앞과 바로 뒤에서.
# 한 번만 결제되어야 한다.
require_relative "support"

Charge.pay!(1) # (앱이 쓸 것을 미리 읽어 두어, 두 번의 클릭이 빨리 끝나게 한다)
Charge.delete_all
Reenact.empty!(Charge)
sleep(10 - (Time.now.to_f % 10) - 0.05)
Charge.pay!(100)
sleep 0.1
Charge.pay!(100)
Reenact.done(Charge.count > 1)
