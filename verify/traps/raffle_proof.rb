# 당첨자는 점수가 가장 높은 사람이다. 이 앱은 점수를 Ractor에서 계산하고, Ractor가 실패하면 첫 응모자를 당첨자로 삼는다.
# (Ractor가 Proven이 세워 둔 문을 부르지 못하던 때에는 언제나 실패했다: 올바른 앱에 "반례"가 났다.)
class RaffleProof < Proven::Proof
  setup do
    Raffle.create!(entrants: "ann,bob,cy")
  end

  action :draw do
    Warning[:experimental] = false
    Raffle.first.draw!
  end

  always "당첨자는 점수가 가장 높은 사람이다" do
    raffle = Raffle.first
    raffle.winner.nil? || raffle.winner == raffle.entrants.split(",").max_by { |name| Raffle.score(name) }
  end
end
