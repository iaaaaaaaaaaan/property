# 영수증 번호는 발급한 초로 만든다. 그 번호가 이미 있으면 앱이 1초를 쉬고(sleep 1) 다음 초의 번호를 쓴다.
# 올바른 앱이다. Proven에서 앱의 sleep 1은 기다리지 않고 시계를 1초 보낸다.
class ReceiptProof < Proven::Proof
  action :issue do
    Receipt.issue!(10)
  end

  always "영수증 번호는 겹치지 않는다" do
    Receipt.count == Receipt.distinct.count(:number)
  end

  bound "영수증은 2장까지" do
    Receipt.count <= 2
  end
end
