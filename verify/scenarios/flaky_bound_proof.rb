$bound_looks = 0
class FlakyBoundProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: -1..1) { |balance:| @a.update!(balance: balance) }
  bound("첫 두 번만 거짓이 아닌 범위") { ($bound_looks += 1) != 2 }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
