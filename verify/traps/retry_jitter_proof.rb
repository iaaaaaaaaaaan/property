# A job that fails while the document has no body yet, and is tried again later (retry_on).
class ProvenTrapUnready < StandardError; end

class ProvenTrapPublishJob < ActiveJob::Base
  retry_on(ProvenTrapUnready, wait: 3.seconds, attempts: 2) { |_job, _error| nil }

  def perform(document)
    raise ProvenTrapUnready, "no body yet" if document.body.blank?

    document.update!(title: document.title.upcase) unless document.title == document.title.upcase
  end
end

class RetryJitterProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "")
    @sent = false
  end

  action :publish do
    next if @sent

    ProvenTrapPublishJob.perform_later(@document)
    @sent = true
  end

  action :write do
    @document.update!(body: "ready") if @document.body.blank?
  end

  always "문서는 하나다" do
    Document.count == 1
  end
end
