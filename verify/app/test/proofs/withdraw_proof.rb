# 출금: 돈이 빠져나가면 감사 기록(별도의 데이터베이스)에 빠짐없이 남고, 알림 메일이 하나씩 나간다.
class WithdrawProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 3)
  end

  action :withdraw, amount: 0..3 do |amount:|
    accepted = amount.positive? && amount <= @account.balance

    # 받아들여진 출금마다 알림 메일이 정확히 하나, 거절된 출금에는 하나도 없어야 합니다.
    assert_enqueued_emails accepted ? 1 : 0 do
      Withdraw.call(account: @account, amount: amount)
    rescue Withdraw::Rejected
      # 잔액보다 많거나 0인 금액은 거절되는 것이 정상입니다.
    end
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
