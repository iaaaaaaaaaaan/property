# 청구서를 내고 거두기를 되풀이한다. id가 uuid라서, 건수를 묶어도(2건까지) 거둘 때마다 전에 없던 id만 남은 세계가 생긴다: 닫히지 않는다.
class UuidChurnProof < Proven::Proof
  opaque_tokens

  action(:issue) { Invoice.create!(amount: 100) }
  action(:void, invoice: Invoice) { |invoice:| invoice.destroy! }

  bound("청구서는 2건까지") { Invoice.count <= 2 }

  always("금액은 음수가 되지 않는다") { Invoice.where("amount < 0").none? }
end
