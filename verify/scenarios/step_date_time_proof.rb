# 걸음 전에는 날짜이던 값이 걸음 뒤에는 시각이 된다(쓰기 전의 쿠폰은 만료일만, 쓴 쿠폰은 만료 시각을 보여 주는 화면의 값).
# 날짜를 어느 시간대의 몇 시로 볼지는 앱이 정하는 일이다. Ruby는 날짜를 UTC 자정으로 보고 견주는데,
# 예전에는 그 순서로 "줄었다", "줄지 않았다"를 판정해서 반례와 증명을 냈다.
class StepDateTimeProof < Proven::Proof
  clock Time.utc(2027, 1, 1)

  setup do
    Coupon.create!(code: "HALF", max_uses: 1, expires_at: Time.utc(2027, 1, 2, 3))
  end

  action :redeem do
    Coupon.redeem!("HALF")
  rescue Coupon::NotRedeemable
    # 다 쓴 쿠폰은 거절된다
  end

  never_decreases "보여 주는 기한은 당겨지지 않는다" do
    coupon = Coupon.find_by!(code: "HALF")
    coupon.uses.zero? ? coupon.expires_at.to_date : coupon.expires_at
  end

  never_increases "보여 주는 기한은 미뤄지지 않는다" do
    Coupon.all.to_h { |coupon| [coupon.code, coupon.uses.zero? ? coupon.expires_at.to_date : coupon.expires_at] }
  end

  never_decreases "만료 시각은 당겨지지 않는다" do
    Coupon.pluck(:code, :expires_at).to_h
  end
end
