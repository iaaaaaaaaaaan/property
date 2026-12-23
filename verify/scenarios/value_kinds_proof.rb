# 소수(BigDecimal)와 기간(15.minutes)은 인자로도, 변수로도, 걸음 전후에 읽는 값으로도 쓸 수 있고 상태의 일부다.
class ValueKindsProof < Proven::Proof
  setup do
    @paid = BigDecimal("0")
    @waited = 0.minutes
    @opened_at = Time.current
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

  always "소수는 소수로, 기간은 기간으로 이어진다" do
    @paid.instance_of?(BigDecimal) && ActiveSupport::Duration === @waited && (Time.current - @opened_at).floor == @waited.to_i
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
