class LoopProof < Proven::Proof
  budget seconds: 2
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:spin) { loop { sleep 0.1 } }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
