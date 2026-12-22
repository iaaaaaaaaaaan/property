class AccountProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: 0..9) { |balance:| @a.update!(balance: balance) }
  always("잔액은 5 이하다") { Account.maximum(:balance) <= 5 }   # FALSE: set(balance: 6)
end
