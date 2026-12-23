# Proven이 찾은 반례의 걸음(redeem, share)을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Document, Coupon)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "쿠폰은 정해진 횟수까지만 쓴다"
document = Document.create!(owner: User.create!(name: "alice"), title: "Plan")
Coupon.create!(code: "SAVE", max_uses: 4, expires_at: Time.utc(2100, 1, 1))
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "redeem"
    begin
      Coupon.redeem!("SAVE")
    rescue Coupon::NotRedeemable
      # 거절해도 된다
    end
  when "share" then document.share! if document.respond_to?(:share!) && document.body.nil?
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Coupon.unscoped.where("uses > max_uses").exists?)
