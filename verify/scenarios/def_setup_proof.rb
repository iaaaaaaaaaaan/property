class DefSetupProof < Proven::Proof
  def setup
    Account.create!(user: User.create!(name: "alice"), balance: -5)
  end
  action(:drain, account: Account) { |account:| account.update!(balance: account.balance - 1) }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
