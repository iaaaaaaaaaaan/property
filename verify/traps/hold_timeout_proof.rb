# 1분이 안 된 자리는 풀리지 않는다 - 는 이 앱에서 참이다. 확정은 결제가 오기를 2초까지 기다리고(Timeout.timeout(2) 안에서 1초씩 쉬며),
# 시간이 다 되면 자리가 1분을 넘겼을 때만 푼다. (Timeout이 Proven의 시계를 보지 못하던 때에는 쉬는 동안 시계만 흘러, 시간이 다 되지
# 않은 채 1분이 지나갔다: 올바른 앱에 "반례"가 났다.)
class HoldTimeoutProof < Proven::Proof
  setup do
    Hold.take!
  end

  action :confirm do
    hold = Hold.first
    hold.confirm! if hold && hold.attempts < 2
  end

  always "1분이 안 된 자리는 풀리지 않는다" do
    Hold.exists?
  end
end
