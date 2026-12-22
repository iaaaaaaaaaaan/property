# 출금: 돈이 빠져나가면 감사 기록(별도의 데이터베이스)에 빠짐없이 남는다.
class WithdrawProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 3)
  end

  action :withdraw, amount: 0..3 do |amount:|
    Withdraw.call(account: @account, amount: amount)
  rescue Withdraw::Rejected
    # 잔액보다 많거나 0인 금액은 거절되는 것이 정상입니다.
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end

  always "빠져나간 돈은 빠짐없이 감사 기록에 남는다" do
    AuditEvent.sum(:amount) == 3 - @account.balance
  end

  sometimes "잔액이 0이 된다" do
    @account.balance.zero?
  end
end
