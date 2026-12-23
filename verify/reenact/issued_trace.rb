# Proven이 찾은 반례의 걸음(issue)을, Proven 없이 실제 앱에서 그대로 밟는다. 증명이 clock으로 정한 대로 시계는
# 2027-01-15 17:00 UTC이고(Rails의 travel_to), 시간대는 증명을 돌린 환경의 것(TZ)이다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "UTC에서 셈하는 앱에서도, 쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다"
travel_to Time.utc(2027, 1, 15, 17)
Reenact.empty!(Coupon)
issued = Time.now
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "issue"

  Promotion.issue_in_utc!("HALF", at: issued) unless Coupon.exists?(code: "HALF")
end
Reenact.done(Coupon.all.any? { |coupon| coupon.expires_at != issued + 6.months })
