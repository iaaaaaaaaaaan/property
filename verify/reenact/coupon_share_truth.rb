# Proven 없이: 네 번까지 쓸 수 있는 쿠폰을 다섯 번 써 본다. 다섯 번째가 통과하는가.
require_relative "support"

Reenact.empty!(Coupon)
Coupon.create!(code: "SAVE", max_uses: 4, expires_at: Time.utc(2100, 1, 1))
5.times do
  Coupon.redeem!("SAVE")
rescue Coupon::NotRedeemable
  # 거절해도 된다
end
Reenact.done(Coupon.unscoped.where("uses > max_uses").exists?)
