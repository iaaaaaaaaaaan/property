class NilDomainProof < Proven::Proof
  setup { @amounts = [1, 9]; @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:withdraw, amount: -> { @amount }) { |amount:| @a.update!(balance: @a.balance - amount) }  # typo: @amount
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
