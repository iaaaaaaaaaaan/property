# 체험판: 체험 기간이 끝난 구독은 무료 요금제(좌석 1개)로 내려간다. 쓰는 좌석이 가진 좌석보다 많아지는 일은 없어야 한다.
# 이 증명은 행동의 인자를 시각에 달린 스코프로 적었다(Subscription.trial_expired). 그 스코프의 "지금"은 증명 파일이
# 읽히는 순간에 한 번 정해지므로, 세계 안에서 시간이 흘러도 따라오지 않는다. 그렇게 쓰면 안 된다고 알려 줘야 한다.
class TrialProof < Proven::Proof
  setup do
    # 어제 체험이 끝난 팀(좌석 3개 중 1개 사용)과, 내일 끝나는 팀(좌석 3개를 모두 사용).
    Subscription.create!(user: User.create!(name: "old"), seats: 3, seats_used: 1, trial_ends_at: 1.day.ago)
    Subscription.create!(user: User.create!(name: "new"), seats: 3, seats_used: 3, trial_ends_at: 1.day.from_now)
    @started = Time.current
  end

  action :next_day do
    travel 1.day
  end

  action :downgrade, subscription: Subscription.trial_expired do |subscription:|
    subscription.downgrade!
  end

  bound "사흘 동안" do
    Time.current < @started + 3.days
  end

  always "쓰는 좌석은 가진 좌석보다 많지 않다" do
    Subscription.where("seats_used > seats").none?
  end

  sometimes "체험이 끝난 구독이 무료 요금제로 내려간다" do
    Subscription.exists?(plan: "free")
  end
end
