# 쿠폰: 지운 쿠폰과 기한이 지난 쿠폰은 쓸 수 없고, 한도보다 많이 쓰이지 않는다.
class CouponProof < Proven::Proof
  clock Time.utc(2027, 1, 1)

  setup do
    @welcome = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: Time.utc(2027, 1, 3))
  end

  action :redeem do
    usable = @welcome.deleted_at.nil? && @welcome.expires_at > Time.current && @welcome.uses < @welcome.max_uses
    uses = @welcome.uses
    begin
      Coupon.redeem!("WELCOME")
    rescue Coupon::NotRedeemable
      # 쓸 수 없는 쿠폰이면 거절이 정상입니다.
    end
    assert_equal usable ? uses + 1 : uses, @welcome.reload.uses, "쓸 수 없는 쿠폰이 쓰였거나, 쓸 수 있는 쿠폰이 거절됐다"
  end

  action :soft_delete do
    @welcome.soft_delete!
  end

  action :restore do
    @welcome.restore!
  end

  action :next_day do
    travel 1.day
  end

  # 시계는 끝없이 흐를 수 있으므로, 만료일 다음 날까지만 살펴봅니다.
  bound "1월 4일까지" do
    Time.current < Time.utc(2027, 1, 5)
  end

  always "쿠폰은 한도보다 많이 쓰이지 않는다" do
    Coupon.unscoped.where("uses > max_uses").none?
  end

  # 걸음마다: 어느 행동도, 어느 순서로도, 이미 쓴 횟수를 되돌리지 못한다.
  never_decreases "쿠폰을 쓴 횟수는 줄지 않는다" do
    Coupon.unscoped.sum(:uses)
  end

  sometimes "쿠폰이 한도까지 쓰인다" do
    Coupon.unscoped.exists?(uses: 2)
  end

  sometimes "지웠던 쿠폰이 한도까지 쓰인 채로 남는다" do
    Coupon.unscoped.where.not(deleted_at: nil).exists?(uses: 2)
  end
end
