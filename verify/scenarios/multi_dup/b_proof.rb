class AccountProof < Proven::Proof
  setup { User.create!(name: "bob") }
  bound("작은 잔액만") { Account.maximum(:balance).to_i <= 3 || Account.exists?(balance: 5) }
  always("사용자가 있다") { User.exists? }
end
