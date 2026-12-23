class ProvenScenarioIdleJob < ActiveJob::Base
  def perform
  end
end

# 확인 블록이 작업을 큐에 넣는다. 확인 블록은 세계를 바꾸면 안 된다.
class JobInCheckProof < Proven::Proof
  setup do
    User.create!(name: "alice")
  end

  always "사용자가 있다" do
    ProvenScenarioIdleJob.perform_later
    User.exists?
  end
end
