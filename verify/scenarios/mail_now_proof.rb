# 그 자리에서 보내는 메일(deliver_now)은 보내는 행동 안에서 assert_emails 로 확인한다.
# (deliver_later 로 보내는 메일은 큐 작업이다: mail_action_proof.rb)
class MailNowProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 2)
    @reminded = 0
  end

  action :remind do
    next if @reminded >= 2

    assert_emails(1) { AccountMailer.withdrawal(@account, 1).deliver_now }
    assert_equal ["alice@example.com"], ActionMailer::Base.deliveries.last.to
    @reminded += 1
  end

  always "알림은 두 번을 넘지 않는다" do
    @reminded <= 2
  end
end
