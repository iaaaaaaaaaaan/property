# Coupon 에는 default_scope { where(deleted_at: nil) } 가 있다.
# 인자 값은 Coupon.unscoped (지워진 것까지 전부) 로 적었다.
class DefaultScopeProof < Proven::Proof
  setup do
    Coupon.create!(code: "WELCOME", expires_at: 1.day.from_now)
  end

  action :soft_delete, coupon: Coupon.unscoped do |coupon:|
    coupon.soft_delete!
  end

  action :restore, coupon: Coupon.unscoped do |coupon:|
    coupon.restore!
  end

  always "쿠폰은 하나다" do
    Coupon.unscoped.count == 1
  end
end
