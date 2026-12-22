# 어떤 인자에서는 행동이 예상하지 못한 예외로 끝난다.
class RaisingActionProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :spend, account: Account, amount: 0..2 do |account:, amount:|
    raise "boom" if amount == 2

    account.update!(balance: account.balance - amount) if account.balance >= amount
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
