# 메일은 그 메일을 보내는 행동 안에서 확인한다. Rails 의 메일 도우미(assert_emails)가 그대로 동작한다.
class MailActionProof < Proven::Proof
  setup { @account = Account.create!(user: User.create!(name: "alice"), balance: 2) }

  action :withdraw do
    next if @account.balance.zero?

    assert_emails(1) { Withdraw.call(account: @account, amount: 1) }
    assert_equal ["alice@example.com"], ActionMailer::Base.deliveries.last.to
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
