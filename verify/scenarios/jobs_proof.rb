class ProvenScenarioTopUpJob < ActiveJob::Base
  def perform(account)
    account.update!(balance: account.balance + 1)
  end
end

# 행동이 작업을 큐에 넣는다. 작업은 그 뒤 언제든 실행될 수 있고, Proven은 그 모든 순서를 본다.
class JobsProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :top_up, account: Account do |account:|
    ProvenScenarioTopUpJob.perform_later(account)
  end

  action :spend, account: Account do |account:|
    account.update!(balance: account.balance - 1) if account.balance.positive?
  end

  bound "기다리는 작업은 2개까지, 잔액은 2까지" do
    pending_jobs.size <= 2 && Account.where("balance > 2").none?
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end

  # 작업이 아직 큐에 있는 동안에는 잔액이 늘지 않는다: 큐에 넣는 것과 실행은 다른 걸음이다.
  sometimes "충전을 요청했지만 아직 잔액이 그대로인 순간이 있다" do
    pending_jobs.any? && Account.sum(:balance).zero?
  end

  sometimes "작업이 실행되어 잔액이 늘어난다" do
    Account.where("balance > 0").exists?
  end
end
