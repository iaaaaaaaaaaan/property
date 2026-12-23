# charge_proof.rb와 같은 앱. 구간이 바뀌는 때를 증명이 직접 겨눈다: 시계를 10초 구간이 끝나기 1초 전에 맞추고
# (clock), 기다리는 걸음을 둔다. 그러면 구간의 양쪽에 떨어지는 두 번의 클릭이 탐색에 들어온다.
class ChargePinnedProof < Proven::Proof
  clock Time.utc(2030, 1, 1, 0, 0, 9)

  action :click_pay do
    Charge.pay!(100)
  end

  action(:wait) { travel 1.second }

  always "구간이 바뀌기 직전에 시작해도, 연달아 눌러도 한 번만 결제된다" do
    Charge.count <= 1
  end

  bound "2초까지만" do
    Time.current < Time.utc(2030, 1, 1, 0, 0, 11)
  end
end
