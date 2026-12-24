# Proven 없이: 이용권 하나를 만들고 본다(look). 그 세계에서 trade가 고를 이용권(프로세스가 도장을 찍은 적이 있고, 도장이 없는 것)이 있으면 바꿔 준다.
require_relative "support"

Reenact.empty!(Pass)
pass = Pass.create!
Pass.look!(pass)
(Pass.stamped? ? Pass.where(level: 0).to_a : []).each { |one| one.update!(redeemed: true) }
Reenact.done(Pass.where(redeemed: true).any?)
