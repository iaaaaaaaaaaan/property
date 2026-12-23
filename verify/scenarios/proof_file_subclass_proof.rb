# 증명 파일 안에서 앱의 클래스를 물려받는 클래스를 정의한다. 그 줄에서 앱의 클래스가 로드되고,
# 그 뒤의 모든 프로세스가 그것을 가진 채 시작한다: 실제 앱의 새 프로세스와 다른 조건에서 탐색하게 된다. 받지 않는다.
class NightlySweepJob < ApplicationJob
  def perform
    Coupon.where("expires_at < ?", Time.current).update_all(deleted_at: Time.current)
  end
end

class ProofFileSubclassProof < Proven::Proof
  setup do
    Coupon.create!(code: "OLD", max_uses: 1, expires_at: 1.day.ago)
  end

  action :sweep do
    NightlySweepJob.perform_later
  end

  always "쿠폰은 하나다" do
    Coupon.unscoped.count == 1
  end
end
