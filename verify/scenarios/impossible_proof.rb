# 닫힌 세계: 잔액은 3에서 0까지 줄어들 뿐이다. 100이 되는 일은 없다.
class ImpossibleProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 3)
  end

  action :spend, account: Account, amount: 1..2 do |account:, amount:|
    account.update!(balance: account.balance - amount) if account.balance >= amount
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end

  sometimes "잔액이 100이 된다" do
    Account.where(balance: 100).exists?
  end
end
