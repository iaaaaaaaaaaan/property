# 같은 증명인데, 되는 이체를 아무것으로도 감싸지 않고 부른다. 앱이 거절하면 블록이 예외로 끝난다.
class TransferBareProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 2)
    Account.create!(user: User.create!(name: "bob"), balance: 1)
  end

  action :transfer, from: Account, to: Account, amount: 1..2 do |from:, to:, amount:|
    if from != to && amount <= from.balance
      TransferFunds.call(source: from, destination: to, amount: amount)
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
