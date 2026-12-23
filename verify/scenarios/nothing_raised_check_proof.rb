# 확인 블록 안의 assert_nothing_raised. 그 안에서 예외가 나면 블록 안의 단언이 실패한 것이고, 성질이 깨진 것이다.
class NothingRaisedCheckProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 1)
    Account.create!(user: User.create!(name: "bob"), balance: 0)
  end

  action :transfer, from: Account, to: Account do |from:, to:|
    TransferFunds.call(source: from, destination: to, amount: 1)
  rescue TransferFunds::Rejected
    # 거절은 정상 동작입니다.
  end

  always "첫 계좌의 잔액으로 나눌 수 있다" do
    assert_nothing_raised { 1 / Account.order(:id).first.balance >= 0 }
  end
end
