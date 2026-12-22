# Proven을 쓰지 않고, 앱 코드만으로 반례의 걸음을 그대로 밟는다.
# 시계는 Rails 자체의 테스트 도우미(travel_to, travel)로 옮긴다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

Reenact.empty!(Coupon)
travel_to Time.utc(2027, 1, 1)
id = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: Time.utc(2027, 1, 3)).id
broken = false

Reenact.recipe.each do |step|
  welcome = Coupon.unscoped.find(id)
  case step.fetch("action")
  when "redeem"
    usable = welcome.deleted_at.nil? && welcome.expires_at > Time.current && welcome.uses < welcome.max_uses
    begin
      Coupon.redeem!("WELCOME")
    rescue Coupon::NotRedeemable
    end
    broken ||= Coupon.unscoped.find(id).uses != (usable ? welcome.uses + 1 : welcome.uses)
  when "soft_delete" then welcome.soft_delete!
  when "restore" then welcome.restore!
  when "next_day" then travel 1.day
  else abort "모르는 행동: #{step["action"]}"
  end
end

violated =
  case Reenact.property
  when "쿠폰은 한도보다 많이 쓰이지 않는다" then Coupon.unscoped.where("uses > max_uses").exists?
  when "행동 redeem 안의 단언은 언제나 통과한다" then broken
  else abort "모르는 성질: #{Reenact.property}"
  end
Reenact.done(violated)
