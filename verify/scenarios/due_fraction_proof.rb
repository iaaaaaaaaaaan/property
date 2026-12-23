# 예약 시각에 초 아래 자리가 있는 작업. 워커는 예약 시각보다 먼저 작업을 실행하지 않는다.
# Proven의 시계는 초 단위로만 크게 움직이므로, 그 초 안에서 예약 시각을 지나지 못했으면 다음 초로 간다.
class DueFractionProof < Proven::Proof
  DUE = Time.utc(2027, 1, 1, 0, 0, 5) + 0.5

  class StampJob < ActiveJob::Base
    def perform(document)
      document.update!(body: Time.current >= DUE ? "제때" : "너무 일찍")
    end
  end

  clock Time.utc(2027, 1, 1)

  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "아직")
    StampJob.set(wait_until: DUE).perform_later(@document)
  end

  always "작업은 예약 시각보다 먼저 실행되지 않는다" do
    Document.where(body: "너무 일찍").none?
  end

  sometimes "작업이 실행된다" do
    Document.exists?(body: "제때")
  end

  sometimes "작업이 실행된 때는 예약 시각에서 1초를 넘기지 않았다" do
    Document.exists?(body: "제때") && Time.current < DUE + 1
  end
end
