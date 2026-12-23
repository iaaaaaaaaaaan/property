# Proven 없이, 빈 테스트 DB에서: 추첨을 한 번 한다. 당첨자는 점수가 가장 높은 사람이어야 한다.
require_relative "support"

Warning[:experimental] = false
Reenact.empty!(Raffle)
Raffle.create!(entrants: "ann,bob,cy")
Raffle.first.draw!
raffle = Raffle.first
Reenact.done(raffle.winner != raffle.entrants.split(",").max_by { |name| Raffle.score(name) })
