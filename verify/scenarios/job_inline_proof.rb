class ProvenScenarioInlineJob < ActiveJob::Base
  self.queue_adapter = :inline

  def perform(account)
    account.update!(balance: account.balance + 1)
  end
end

# 큐 어댑터가 test가 아니면(여기서는 inline: 큐에 넣는 즉시 실행) 작업이 '나중에' 실행되는 경우를
# 탐색할 수 없다. 운영 환경에서는 나중에 실행될 것이므로, 증명됐다고 하지 않는다.
class JobInlineProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :top_up, account: Account do |account:|
    ProvenScenarioInlineJob.perform_later(account) if account.balance < 2
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
