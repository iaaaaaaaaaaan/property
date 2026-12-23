# 같은 증명인데, 되는 이체를 assert_difference로 감쌌다. 그 단언이 말하는 것은 기록의 수이지 "예외가 없다"가 아니다:
# 블록이 예외로 끝나면 단언이 실패한 것이 아니라 행동이 예외로 끝난 것이다.
class TransferCountedProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 2)
    Account.create!(user: User.create!(name: "bob"), balance: 1)
  end

  action :transfer, from: Account, to: Account, amount: 1..2 do |from:, to:, amount:|
    if from != to && amount <= from.balance
      assert_difference -> { Transfer.count }, 1 do
        TransferFunds.call(source: from, destination: to, amount: amount)
      end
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
