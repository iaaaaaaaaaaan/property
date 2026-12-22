$n = 0
class MismatchProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:flip) { $n += 1; @a.update!(balance: $n.odd? ? 1 : 2) }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
