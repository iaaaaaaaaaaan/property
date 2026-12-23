# 해시와 Set을 견주는 걸음 성질을 올바른 앱에서. 해시는 키마다 견준다: 한 쿠폰의 쓴 횟수가 늘어도 "줄었다"고 하지 않는다.
class StepHashProof < Proven::Proof
  clock Time.utc(2027, 1, 1)

  setup do
    Coupon.create!(code: "A", max_uses: 2, expires_at: Time.utc(2027, 1, 3))
    Coupon.create!(code: "B", max_uses: 1, expires_at: Time.utc(2027, 1, 3))
  end

  action :redeem, code: %w[A B] do |code:|
    Coupon.redeem!(code)
  rescue Coupon::NotRedeemable
    # 다 쓴 쿠폰이면 거절이 정상입니다.
  end

  never_decreases "어느 쿠폰도 쓴 횟수가 줄지 않는다" do
    Coupon.pluck(:code, :uses).to_h
  end

  never_increases "어느 쿠폰도 남은 횟수가 늘지 않는다" do
    Coupon.pluck(:code, :max_uses, :uses).to_h { |code, max, uses| [code, max - uses] }
  end

  never_decreases "있던 쿠폰은 사라지지 않는다" do
    Coupon.pluck(:code).to_set
  end

  sometimes "쿠폰이 다 쓰인다" do
    Coupon.where("uses < max_uses").none?
  end
end
