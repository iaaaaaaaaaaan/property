# 잔액은 음수가 되지 않는다.
# 이 앱은 출금 요청 백 번에 한 번꼴로(rand(100) < 1) 잔액 검사를 빼먹은 새 코드를 태운다.
class CanaryProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :withdraw, account: Account do |account:|
    Withdraw.call(account: account, amount: 2)
  rescue Withdraw::Rejected
    # 거절해도 된다
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
