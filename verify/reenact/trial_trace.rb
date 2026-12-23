# Proven이 찾은 반례의 걸음(next_day, downgrade)을, Proven 없이 실제 앱에서 그대로 밟는다.
# downgrade 걸음에서는 그 구독이 그 순간 정말로 '체험이 끝난 구독'인지도 확인한다(아니면 있을 수 없는 걸음이다).
# 하루는 정확히 하루로 흐르게 한다: Rails의 travel은 옮겨 간 시각의 초 아래 자리를 버리므로(with_usec: false),
# 그대로 쓰면 '하루 뒤'가 실제보다 조금 이른 시각이 된다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

Reenact.empty!(User, Subscription)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "쓰는 좌석은 가진 좌석보다 많지 않다"
Subscription.create!(user: User.create!(name: "old"), seats: 3, seats_used: 1, trial_ends_at: 1.day.ago)
Subscription.create!(user: User.create!(name: "new"), seats: 3, seats_used: 3, trial_ends_at: 1.day.from_now)
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "next_day" then travel_to Time.now + 1.day, with_usec: true
  when "downgrade"
    id = step.fetch("args").fetch("subscription").fetch("id")
    abort "그 순간 체험이 끝난 구독이 아닙니다: Subscription##{id}" unless Subscription.trial_expired.exists?(id: id)
    Subscription.find(id).downgrade!
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Subscription.where("seats_used > seats").exists?)
