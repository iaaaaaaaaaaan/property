# 앱은 출금 알림을 deliver_later 로 보낸다: 메일 배달은 큐 작업이다. assert_emails 는 그 작업을 블록 안에서
# 그 자리에서 실행해 버리므로("메일이 나중에 배달되는 경우"가 세계에서 빠진다) 증명됐다고 하지 않는다.
# 큐에 들어갔는지는 assert_enqueued_emails 로 단언한다(test/proofs/withdraw_proof.rb).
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
