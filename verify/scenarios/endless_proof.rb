# 이체 기록이 끝없이 쌓이는 세계. 범위를 정하지 않았으므로 끝까지 볼 수 없다.
class EndlessProof < Proven::Proof
  budget states: 150

  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
    Account.create!(user: User.create!(name: "bob"), balance: 2)
  end

  action :transfer, from: Account, to: Account, amount: 1..3 do |from:, to:, amount:|
    TransferFunds.call(source: from, destination: to, amount: amount)
  rescue TransferFunds::Rejected
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
