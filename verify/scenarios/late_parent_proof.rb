class LateParentProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: -1..1) { |balance:| @a.update!(balance: balance) }
end
class LateChildProof < LateParentProof
  sometimes("1이 된다") { Account.exists?(balance: 1) }
end
class LateParentProof
  always("음수가 아니다") { Account.where("balance < 0").none? }
end
