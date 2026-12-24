# 청구서의 id는 실행할 때마다 새로 뽑는 uuid다. 그 값은 '매번 새롭고 서로 다른 값'일 뿐이라고 적고(opaque_tokens) 확인한다.
class UuidOpaqueProof < Proven::Proof
  opaque_tokens

  action(:issue) { Invoice.create!(amount: 100) }
  action(:discount, invoice: Invoice) { |invoice:| invoice.discount! }

  bound("청구서는 2건까지") { Invoice.count <= 2 }

  always("금액은 음수가 되지 않는다") { Invoice.where("amount < 0").none? }
end
