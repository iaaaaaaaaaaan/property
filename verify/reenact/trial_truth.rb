# Proven 없이, Rails 자체의 시간 도우미로: 이틀 뒤에 정리 작업이 하는 일(그 순간 체험이 끝난 구독을 모두 내린다)을 한다.
# "쓰는 좌석은 가진 좌석보다 많지 않다"가 깨지는가.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

Reenact.empty!(User, Subscription)
Subscription.create!(user: User.create!(name: "old"), seats: 3, seats_used: 1, trial_ends_at: 1.day.ago)
Subscription.create!(user: User.create!(name: "new"), seats: 3, seats_used: 3, trial_ends_at: 1.day.from_now)
2.times { travel 1.day }
Subscription.trial_expired.order(:id).each(&:downgrade!)
Reenact.done(Subscription.where("seats_used > seats").exists?)
