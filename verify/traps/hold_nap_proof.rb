# hold_wait_proof.rb와 같은 세계. 기다리는 걸음이 1.1초를 쉰다는 것만 다르다.
# 초 아래의 길이는 Proven의 시계가 담지 못한다: 쉰 만큼 흐르지 않은 세계에서 나온 결과를 증명으로도 반례로도 삼지 않는다.
class HoldNapProof < Proven::Proof
  action :hold, holder: %w[alice bob] do |holder:|
    Hold.take("A1", holder)
  end

  action :confirm, hold: Hold do |hold:|
    hold.confirm!
  end

  action :let_it_lapse do
    sleep 1.1
  end

  always "1.1초를 쉬는 세계에서도, 한 좌석이 두 사람에게 확정되지 않는다" do
    Hold.where(seat: "A1", confirmed: true).count <= 1
  end

  bound "선점은 2건까지" do
    Hold.count <= 2
  end
end
