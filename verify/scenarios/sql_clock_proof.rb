# WELCOME 쿠폰은 하루 뒤에 만료되고, OLD 쿠폰은 이미 만료됐다.
# 행동 wait 는 시계를 이틀 앞으로 돌리고(travel), 행동 sweep 은 앱의 Coupon.sweep_expired! 를 부른다:
#   scope :expired, -> { where("expires_at < CURRENT_TIMESTAMP") }
# 적은 세계에서는 wait → sweep 이면 WELCOME 도 지워진다.
class SqlClockProof < Proven::Proof
  setup do
    @start = Time.current.to_i
    Coupon.create!(code: "WELCOME", expires_at: 1.day.from_now)
    Coupon.create!(code: "OLD", expires_at: 1.day.ago)
  end

  action :wait, days: -> { Time.current.to_i < @start + 4 * 86_400 ? [2] : [] } do |days:|
    travel days.days
  end

  action :sweep do
    Coupon.sweep_expired!
  end

  always "WELCOME 쿠폰은 지워지지 않는다" do
    Coupon.exists?(code: "WELCOME")
  end

  sometimes "만료된 WELCOME 쿠폰은 치워진다" do
    !Coupon.exists?(code: "WELCOME")
  end
end
