# 청구서의 금액은 음수가 되지 않는다 - 는 거짓이다(할인을 두 번 하면 음수다). 청구서의 id는 실행할 때마다 새로 뽑는 uuid다.
class UuidProof < Proven::Proof
  action(:issue) { Invoice.create!(amount: 100) }
  action(:discount, invoice: Invoice) { |invoice:| invoice.discount! }

  bound("청구서는 1건까지") { Invoice.count <= 1 }

  always("금액은 음수가 되지 않는다") { Invoice.where("amount < 0").none? }
end
