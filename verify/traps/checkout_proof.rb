# paid인 청구서에는 결제 기록이 있다 - 는 이 앱에서 거짓이다. 결제 대행사에게 2초를 주는데(Timeout.timeout(2)), 대행사의 시험 환경은
# 7로 끝나는 금액에 3초를 쉰다(sleep 3). 시간이 다 되면 앱은 "어차피 끝나겠지" 하고 paid로 적는다 - 결제된 것은 없다.
# (Proven의 sleep은 기다리지 않고 시계를 보낸다. Timeout이 그 시계를 보지 못하던 때에는 시간이 다 되는 일이 없었다.)
class CheckoutProof < Proven::Proof
  setup do
    Invoice.create!(amount: 5)
    Invoice.create!(amount: 7)
  end

  action :pay, invoice: -> { Invoice.where(status: "open") } do |invoice:|
    Checkout.pay(invoice)
  end

  always "paid인 청구서에는 결제 기록이 있다" do
    Invoice.where(status: "paid").all? { |invoice| invoice.charges.exists? }
  end
end
