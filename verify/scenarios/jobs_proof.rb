class ProvenScenarioJob < ApplicationJob
  def perform
  end
end

# 행동이 작업을 큐에 넣는다. 그 작업이 나중에 무엇을 할지는 아직 탐색하지 못한다.
class JobsProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :enqueue do
    ProvenScenarioJob.perform_later
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
