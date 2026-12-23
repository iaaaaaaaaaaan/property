# Proven 없이: 행사를 만들고 이틀 뒤, 그 순간 보이는 모든 행사(Offer.all) 가운데 기한이 지난 것이 있는가.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

abort "DB가 비어 있지 않습니다" unless Offer.unscoped.count.zero?
Offer.create!(code: "SPRING", expires_at: 1.day.from_now)
violated = false
3.times do
  violated ||= Offer.all.any? { |offer| offer.expires_at <= Time.current }
  travel 1.day
end
Reenact.done(violated)
