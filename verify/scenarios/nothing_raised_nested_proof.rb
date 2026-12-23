# "여기서는 예외가 나지 않는다"고 적은 증명(assert_nothing_raised). 그 안에서 예외가 나면 그 단언이 실패한 것이다 -
# 안쪽에 assert_difference가 한 겹 더 있어도 그렇다. (잔액이 모자란 이체를 앱이 거절하는 것은 올바른 동작이고,
# 틀린 것은 "언제나 된다"고 적은 증명이다.)
class NothingRaisedNestedProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 1)
    Account.create!(user: User.create!(name: "bob"), balance: 0)
  end

  action :transfer, from: Account, to: Account do |from:, to:|
    next if from == to

    assert_nothing_raised do
      assert_difference -> { Transfer.count }, 1 do
        TransferFunds.call(source: from, destination: to, amount: 1)
      end
    end
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
