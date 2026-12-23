# Proven 없이, 실제 시계로: 2초 뒤에 끝나는 쿠폰을 만들고, 3초를 정말로 기다린 뒤, 쓴다. 거절되어야 한다.
require_relative "support"

Reenact.empty!(Coupon)
welcome = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: 2.seconds.from_now)
sleep 3 # wait()
usable = welcome.deleted_at.nil? && welcome.expires_at > Time.current && welcome.uses < welcome.max_uses
uses = welcome.uses
begin
  Coupon.redeem!("WELCOME")
rescue Coupon::NotRedeemable
  # 거절이 정상
end
Reenact.done(welcome.reload.uses != (usable ? uses + 1 : uses))
