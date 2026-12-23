# 이체: 규칙으로 되는 이체는 받아 주고, 안 되는 이체는 거절한다. 받아 줘야 할 것을 거절하는 것도 버그다.
class TransferAllowedProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 2)
    Account.create!(user: User.create!(name: "bob"), balance: 1)
  end

  action :transfer, from: Account, to: Account, amount: 1..2 do |from:, to:, amount:|
    if from != to && amount <= from.balance
      assert_nothing_raised { TransferFunds.call(source: from, destination: to, amount: amount) }
    else
      assert_raises(TransferFunds::Rejected) { TransferFunds.call(source: from, destination: to, amount: amount) }
    end
  end

  bound "이체 기록은 2건까지" do
    Transfer.count <= 2
  end

  always "돈은 생기지도 사라지지도 않는다" do
    Account.sum(:balance) == 3
  end
end
