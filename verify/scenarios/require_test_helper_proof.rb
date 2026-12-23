require "test_helper" # Rails의 테스트 파일은 모두 이렇게 시작한다. 증명 파일도 그렇게 시작해도 된다.

class RequireTestHelperProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 2)
    Account.create!(user: User.create!(name: "bob"), balance: 0)
  end

  action :transfer, from: Account, to: Account, amount: 1..2 do |from:, to:, amount:|
    TransferFunds.call(source: from, destination: to, amount: amount)
  rescue TransferFunds::Rejected
    # 거절해도 된다
  end

  bound "이체 기록은 2건까지" do
    Transfer.count <= 2
  end

  always "돈은 생기지도 사라지지도 않는다" do
    Account.sum(:balance) == 2
  end
end
