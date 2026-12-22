# Coupon 에는 default_scope { where(deleted_at: nil) } 가 있다.
# 앱은 지워진 쿠폰의 코드를 바꾸는 것을 막지 않는다 → soft_delete 뒤 rename_deleted 이면 성질이 깨진다.
class DefaultScopeProvedProof < Proven::Proof
  setup do
    Coupon.create!(code: "WELCOME", expires_at: 1.day.from_now)
    Coupon.create!(code: "SPRING", expires_at: 1.day.from_now)
  end

  action :soft_delete, coupon: Coupon do |coupon:|
    coupon.soft_delete!
  end

  action :rename_deleted, coupon: Coupon.unscoped.where.not(deleted_at: nil) do |coupon:|
    coupon&.update!(code: "HACKED")
  end

  always "지워진 쿠폰의 코드는 바뀌지 않는다" do
    Coupon.unscoped.where(code: "HACKED").none?
  end
end
