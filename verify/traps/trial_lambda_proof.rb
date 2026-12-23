# trial_proof.rb와 같은 증명이고, 인자를 람다로 적었다: 그 순간 체험 기간이 끝나 있는 구독.
class TrialLambdaProof < Proven::Proof
  setup do
    # 어제 체험이 끝난 팀(좌석 3개 중 1개 사용)과, 내일 끝나는 팀(좌석 3개를 모두 사용).
    Subscription.create!(user: User.create!(name: "old"), seats: 3, seats_used: 1, trial_ends_at: 1.day.ago)
    Subscription.create!(user: User.create!(name: "new"), seats: 3, seats_used: 3, trial_ends_at: 1.day.from_now)
    @started = Time.current
  end

  action :next_day do
    travel 1.day
  end

  # 매일 도는 정리 작업이 하는 일: 그 순간 체험 기간이 끝나 있는 구독을 내린다.
  action :downgrade, subscription: -> { Subscription.trial_expired } do |subscription:|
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
