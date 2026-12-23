# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 이용권을 제때 쓰고, 한 번 더 쓰려 하고, 새 이용권을 6초 뒤에 쓰려 한다.
# 제때 쓴 것만 쓰여야 한다.
require_relative "support"

Reenact.empty!(Voucher)
first = Voucher.issue!
in_time = first.use!
again = Voucher.find(first.id).use!
late = Voucher.issue!
sleep 6
too_late = Voucher.find(late.id).use!
Reenact.done(!in_time || again || too_late || Voucher.where("uses > 1").exists?)
