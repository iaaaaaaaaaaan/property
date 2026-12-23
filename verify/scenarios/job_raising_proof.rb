class ProvenScenarioFragileJob < ActiveJob::Base
  def perform(account)
    raise "boom" if account.balance.zero?
  end
end

# 작업이 예외로 끝난다. 실제 큐가 그 작업을 다시 시도할지는 알 수 없으므로 증명됐다고 하지 않는다.
class JobRaisingProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :spend_and_notify, account: Account do |account:|
    next if account.balance.zero?

    account.update!(balance: account.balance - 1)
    ProvenScenarioFragileJob.perform_later(account)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
