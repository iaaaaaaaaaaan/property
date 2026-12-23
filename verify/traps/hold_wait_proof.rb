# 좌석을 1초 동안 맡아 두고, 맡은 사람이 확정한다. 이 앱은 확정할 때 맡은 것이 이미 풀려 남에게 갔는지 보지 않는다.
# 맡은 것이 풀리기를 기다리는 걸음을 Rails 테스트에서 하듯이 sleep으로 적었다. Proven에서 sleep은 기다리지 않고,
# 초 단위로 쉬면 그만큼 시계가 흐른다(sleep 2는 travel 2.seconds와 같다).
class HoldWaitProof < Proven::Proof
  action :hold, holder: %w[alice bob] do |holder:|
    Hold.take("A1", holder)
  end

  action :confirm, hold: Hold do |hold:|
    hold.confirm!
  end

  action :let_it_lapse do
    sleep 2
  end

  always "한 좌석이 두 사람에게 확정되지 않는다" do
    Hold.where(seat: "A1", confirmed: true).count <= 1
  end

  bound "선점은 2건까지" do
    Hold.count <= 2
  end
end
