# 범위 안의 상태(이체 기록 2건)에서 시작한 행동의 단언이 실패한다. 그 행동은 범위 밖 상태(3건)로 끝난다.
class CutAssertionProof < Proven::Proof
  setup do
    alice = User.create!(name: "alice")
    bob = User.create!(name: "bob")
    Account.create!(user: alice, balance: 5)
    Account.create!(user: bob, balance: 0)
  end

  action :transfer do
    before = Account.sum(:balance)
    TransferFunds.call(source: Account.first, destination: Account.second, amount: 1)
    Account.first.update!(balance: 100) if Transfer.count == 3 # 세 번째 이체에서 돈이 생긴다
    assert_equal before, Account.sum(:balance)
  rescue TransferFunds::Rejected
  end

  bound "이체 기록은 2건까지" do
    Transfer.count <= 2
  end
end
