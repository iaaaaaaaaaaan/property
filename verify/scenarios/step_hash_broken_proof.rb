# 해시와 Set을 견주는 걸음 성질이 깨질 때: 어느 키의 값이 줄었는지, Set에서 무엇이 빠졌는지를 함께 보여 준다.
class StepHashBrokenProof < Proven::Proof
  clock Time.utc(2027, 1, 1)

  setup do
    Coupon.create!(code: "A", max_uses: 1, expires_at: Time.utc(2027, 1, 3))
    Coupon.create!(code: "B", max_uses: 1, expires_at: Time.utc(2027, 1, 3))
  end

  action :redeem, code: %w[A B] do |code:|
    Coupon.redeem!(code)
  rescue Coupon::NotRedeemable
    # 다 쓴 쿠폰이면 거절이 정상입니다.
  end

  # 다 쓴 쿠폰을 처음으로 돌려놓는다(쓴 횟수가 줄어든다).
  action :reset, code: %w[A B] do |code:|
    Coupon.where(code: code).where("uses >= max_uses").update_all(uses: 0)
  end

  # 다 쓴 쿠폰을 치운다(쿠폰이 사라진다).
  action :sweep do
    Coupon.where("uses >= max_uses").delete_all
  end

  never_decreases "어느 쿠폰도 쓴 횟수가 줄지 않는다" do
    Coupon.pluck(:code, :uses).to_h
  end

  never_decreases "있던 쿠폰은 사라지지 않는다" do
    Coupon.pluck(:code).to_set
  end

  never_increases "쿠폰은 새로 생기지 않는다" do
    Coupon.pluck(:code).to_set
  end
end
