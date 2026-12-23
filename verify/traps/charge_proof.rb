# 결제 단추를 연달아 눌러도 한 번만 결제된다. 이 앱은 금액과 '10초 구간의 번호'로 만든 키로 중복을 막는다.
# 두 번의 클릭이 구간이 바뀌는 곳의 양쪽에 떨어지면 두 번 결제된다.
class ChargeProof < Proven::Proof
  action :click_pay do
    Charge.pay!(100)
  end

  always "연달아 눌러도 한 번만 결제된다" do
    Charge.count <= 1
  end
end
