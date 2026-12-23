# 소수(BigDecimal)와 기간(15.minutes)은 인자로도, 변수로도, 걸음 전후에 읽는 값으로도 쓸 수 있고 상태의 일부다.
class ValueKindsProof < Proven::Proof
  setup do
    @paid = BigDecimal("0")
    @waited = 0.minutes
    @opened_at = Time.current
    @shift = 1.day / 3 # 28,800초이고 "며칠 몇 시간" 같은 부분이 없는 기간
    @share = 1 / 3r
    User.create!(name: "alice")
  end

  action :fee, rate: [BigDecimal("0.1"), BigDecimal("0.25")] do |rate:|
    @paid += rate * 100
  end

  action :wait, by: [5.minutes, 10.minutes] do |by:|
    travel by
    @waited += by
  end

  bound "수수료는 35까지, 15분 동안" do
    @paid <= 35 && @waited <= 15.minutes
  end

  # (흐른 시간은 "기다린 만큼 이상"이라고만 적는다. "정확히 기다린 만큼"은 걸음과 걸음 사이에 시간이 전혀 흐르지 않을 때만
  # 참이고, 실제 앱에서는 걸음 사이에도 시간이 흐른다 - same_second_proof.rb 가 그 경우다.)
  always "소수는 소수로, 기간은 기간으로 이어진다" do
    @paid.instance_of?(BigDecimal) && ActiveSupport::Duration === @waited && (Time.current - @opened_at).floor >= @waited.to_i
  end

  always "나눈 기간과 유리수도 그 값 그대로 이어진다" do
    @shift.to_i == 28_800 && @shift == 8.hours && @share == Rational(1, 3) && @share * 3 == 1
  end

  never_decreases "낸 수수료는 줄지 않는다" do
    @paid
  end

  never_decreases "기다린 시간은 줄지 않는다" do
    @waited
  end

  sometimes "수수료를 35만큼 낸다" do
    @paid == BigDecimal("35")
  end

  sometimes "15분을 기다린다" do
    @waited == 15.minutes
  end
end
