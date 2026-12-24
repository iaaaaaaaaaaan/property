# Proven 없이: 바우처를 내고 그 코드로 곧바로 쓰기를 1,200번 한다 - 증명의 걸음(issue_and_use)이 하는 그대로, 더 여러 번.
# 코드가 16진수 네 자리(65,536가지)면 그 가운데 둘의 코드가 겹치고(1,200장이 모두 다를 확률은 십만에 둘이 안 된다), 그때 먼저
# 낸 바우처가 두 번 쓰인다. 증명의 범위(3장까지)에서는 같은 일이 2만 번에 한 번쯤 일어난다: 여기서는 그것을 기다리지 않고
# 장수를 늘려서 본다. 코드가 길면 1,200장 모두 한 번씩만 쓰인다.
require_relative "support"

Reenact.empty!(Voucher)
1_200.times { Voucher.redeem!(Voucher.issue!) }
Reenact.done(Voucher.where("uses > 1").any?)
