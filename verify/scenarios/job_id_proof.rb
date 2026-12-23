class ProvenScenarioStampJob < ActiveJob::Base
  def perform(document)
    document.update!(body: "stamped by #{job_id}")
  end
end

# 작업이 무작위로 정해지는 자기 id를 DB에 남긴다. 같은 걸음이 매번 다른 상태를 만드는 셈이므로
# 모든 경우를 봤다고 말할 수 없다.
class JobIdProof < Proven::Proof
  setup do
    Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "")
  end

  action :stamp, document: Document do |document:|
    ProvenScenarioStampJob.perform_later(document) if document.body.empty? && pending_jobs.empty?
  end

  always "문서는 하나다" do
    Document.count == 1
  end
end
