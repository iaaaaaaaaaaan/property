# Proven 없이, Rails 테스트가 하듯이(travel_to로 2027-01-15 17:00 UTC), 이 환경의 시간대(TZ)에서:
# UTC에서 여섯 달을 더하는 발급을 한 번 한다. 쿠폰은 발급한 곳의 시각으로 여섯 달 뒤 같은 시각에 끝나야 한다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

abort "서머타임이 있는 시간대가 아닙니다(TZ=#{ENV["TZ"].inspect})" if Time.local(2027, 1, 15).utc_offset == Time.local(2027, 7, 15).utc_offset
travel_to Time.utc(2027, 1, 15, 17)
Reenact.empty!(Coupon)
issued = Time.now
Promotion.issue!("FULL", at: issued)
abort "올바른 발급도 어긋납니다" unless Coupon.find_by!(code: "FULL").expires_at == issued + 6.months
Coupon.delete_all
Promotion.issue_in_utc!("HALF", at: issued)
Reenact.done(Coupon.all.any? { |coupon| coupon.expires_at != issued + 6.months })
