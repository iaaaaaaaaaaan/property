class ProvenScenarioSweepJob < ActiveJob::Base
  def perform
    Coupon.unscoped.where(expires_at: ..Time.current).delete_all
  end
end

# 쿠폰을 발급할 때마다, 그 쿠폰의 기한에 맞춰 '기한이 지난 쿠폰을 지우는 작업'을 예약한다. 틀린 데가 없는 코드다.
# 탐색은 걸음을 곧바로 이어 실행하므로 두 쿠폰의 기한이 같은 초 안에 모이고, 첫 작업이 두 쿠폰을 함께 지운다.
# 걸음 사이에 1초가 흐르면 첫 작업은 첫 쿠폰만 지운다: 둘 다 실제로 일어나는 일이다.
class ScheduledSweepProof < Proven::Proof
  setup do
    @issued = 0
  end

  action :issue do
    next if @issued >= 2

    @issued += 1
    coupon = Coupon.create!(code: "C#{@issued}", expires_at: 10.minutes.from_now)
    ProvenScenarioSweepJob.set(wait_until: coupon.expires_at).perform_later
  end

  always "쿠폰은 두 장까지 있다" do
    Coupon.unscoped.count <= 2
  end
end
