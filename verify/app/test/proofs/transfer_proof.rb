# 계좌 이체: 돈은 어디서 생기지도 사라지지도 않고, 잔액은 음수가 되지 않는다.
class TransferProof < Proven::Proof
  setup do
    alice = User.create!(name: "alice")
    bob = User.create!(name: "bob")
    Account.create!(user: alice, balance: 5)
    Account.create!(user: bob, balance: 2)
  end

  action :transfer, from: Account, to: Account, amount: -1..8 do |from:, to:, amount:|
    TransferFunds.call(source: from, destination: to, amount: amount)
  rescue TransferFunds::Rejected
    # 거절은 정상 동작입니다.
  end

  # 이체 기록(transfers)은 끝없이 쌓이므로, 기록이 3건 이하인 동안만 살펴봅니다.
  bound "이체 기록은 3건까지" do
    Transfer.count <= 3
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end

  always "돈은 생기지도 사라지지도 않는다" do
    Account.sum(:balance) == 7
  end

  sometimes "이체가 실제로 일어난다" do
    Transfer.exists?
  end
end
