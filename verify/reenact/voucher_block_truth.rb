# Proven 없이, 빈 테스트 DB에서: 이용권을 제때 쓰고, Timecop의 블록 안에서(6초 뒤로 멈춘 시계로) 한 번 더 쓰려 한다.
# 늦게 온 것은 쓰이지 않아야 하고, 이용권은 한 번만 쓰여야 한다.
require_relative "support"
require "timecop"

Reenact.empty!(Voucher)
Voucher.issue!
Voucher.first.use!
late = Timecop.freeze(Time.now + 6) { Voucher.first.use! }
Reenact.done(late || Voucher.first.uses > 1)
