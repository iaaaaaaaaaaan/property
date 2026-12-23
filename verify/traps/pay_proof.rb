# 결제는 언제나 성공한다 - 는 거짓이다: 결제 대행사는 세 번에 두 번 거절한다(Gateway.pay가 그때마다 rand로 정한다).
class PayProof < Proven::Proof
  action(:pay) { assert_equal :ok, Gateway.pay }
end
