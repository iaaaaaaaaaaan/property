# Proven 없이: 초대를 만들고 두 번 쓴다. 쓰인 횟수가 1을 넘으면 깨진 것이다.
require_relative "support"

Reenact.empty!(Invite)
invite = Invite.create!
2.times { Invite.redeem!(invite.code) }
Reenact.done(Invite.where("uses > 1").any?)
