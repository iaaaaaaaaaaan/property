class CutCountProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }
  action(:set, balance: 0..9) { |balance:| @a.update!(balance: balance) }
  bound("잔액 4 이하") { Account.maximum(:balance) <= 4 }
  always("계좌가 있다") { Account.exists? }
end
