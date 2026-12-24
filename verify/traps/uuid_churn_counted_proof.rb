# 같은 세계를, 보고서가 알려 준 대로: 낸 횟수를 증명의 변수로 세어 그것으로 범위를 정한다(id가 수가 아니라 id로는 셀 수 없다).
class UuidChurnCountedProof < Proven::Proof
  opaque_tokens

  action(:issue) do
    Invoice.create!(amount: 100)
    @made = @made.to_i + 1
  end
  action(:void, invoice: Invoice) { |invoice:| invoice.destroy! }

  bound("청구서는 두 번까지 낸다") { @made.to_i <= 2 }

  always("금액은 음수가 되지 않는다") { Invoice.where("amount < 0").none? }
  sometimes("낸 청구서를 모두 거둔다") { @made.to_i == 2 && Invoice.none? }
end
