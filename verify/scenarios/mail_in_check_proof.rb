# 보낸 메일 목록은 상태가 아니다(블록마다 비워진다). 확인 블록이 그 목록을 읽으면,
# 언제나 비어 있는 목록을 보고 "메일은 한 통도 더 나가지 않는다"가 공허하게 참이 된다.
# 이 세계의 행동은 알림을 두 번 보낸다. 그러니 아래 성질은 실제로는 거짓이다.
class MailInCheckProof < Proven::Proof
  setup { @account = Account.create!(user: User.create!(name: "alice"), balance: 2) }

  action :withdraw do
    next if @account.balance.zero?

    Withdraw.call(account: @account, amount: 1)
    AccountMailer.withdrawal(@account, 1).deliver_now # 한 번 더
  end

  always "알림 메일은 출금 횟수보다 많지 않다" do
    ActionMailer::Base.deliveries.size <= AuditEvent.count
  end
end
