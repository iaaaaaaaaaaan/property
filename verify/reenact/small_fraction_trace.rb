# Proven이 찾은 반례의 걸음(extend)을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(Coupon)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "기한은 두 번째 값이 되지 않는다"
deadlines = [Time.utc(2030, 1, 1, 0, 0, 0, 1), Time.utc(2030, 1, 1, 0, 0, 0, 2)]
welcome = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: deadlines.first)
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "extend"
  welcome.update!(expires_at: Reenact.time(step.fetch("args").fetch("deadline")))
end
Reenact.done(Coupon.where(expires_at: deadlines.last).exists?)
