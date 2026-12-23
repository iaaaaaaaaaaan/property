# checkout_proof.rb와 같은 앱, 같은 성질. 세계가 '청구서 하나를 이미 낸 상태'에서 시작한다: setup 안에서도 Timeout이 쓰인다.
class CheckoutPaidProof < Proven::Proof
  setup do
    Checkout.pay(Invoice.create!(amount: 5))
    Invoice.create!(amount: 7)
  end

  action :pay, invoice: -> { Invoice.where(status: "open") } do |invoice:|
    Checkout.pay(invoice)
  end

  always "(하나는 이미 낸 세계) paid인 청구서에는 결제 기록이 있다" do
    Invoice.where(status: "paid").all? { |invoice| invoice.charges.exists? }
  end
end
