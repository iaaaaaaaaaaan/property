class NotimplProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:refund) { raise NotImplementedError, "환불은 아직" }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
