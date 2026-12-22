class OpenTxProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:open) { ActiveRecord::Base.connection.begin_transaction; @a.update!(balance: 1) }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
