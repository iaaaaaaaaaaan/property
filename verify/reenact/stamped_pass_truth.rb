# Proven 없이: 이용권 하나를 만들고 본다(look). 그 세계에서 trade가 고를 이용권(도장 없이 late)이 있으면 바꿔 준다.
# 순서마다 새 프로세스여야 하므로('도장을 찍은 적이 있다'를 프로세스가 기억한다) 이 스크립트는 탐색이 찾았던 순서 하나만 밟는다.
require_relative "support"

Reenact.empty!(Pass)
pass = Pass.create!
Pass.look!(pass)
Pass.where(note: "late", level: 0).each { |one| one.update!(redeemed: true) }
Reenact.done(Pass.where(redeemed: true).any?)
