# 변수에 담아 둔 시각은 다음 블록에서도 제 시간대를 안다(TZ=America/New_York으로 실행한다).
# 예전에는 "UTC보다 다섯 시간 늦은 시각"으로만 전해져서, 여섯 달 뒤(서머타임이 시작된 뒤)를 계산하면
# 한 시간 어긋났고, 올바른 앱에 반례를 냈다.
class CarriedZoneProof < Proven::Proof
  clock Time.utc(2027, 1, 15, 17)

  setup do
    @issued = Time.now # 이 컴퓨터의 시간대를 아는 시각
    @eastern = @issued.in_time_zone("Eastern Time (US & Canada)") # Rails의 시간대를 아는 시각
    @tokyo = Time.new(2027, 1, 15, 12, 0, 0, "+09:00") # 시간대 없이 시차만 아는 시각
    Coupon.create!(code: "LOCAL", max_uses: 1, expires_at: @issued + 6.months)
    Coupon.create!(code: "EAST", max_uses: 1, expires_at: @eastern + 6.months)
    Coupon.create!(code: "TOKYO", max_uses: 1, expires_at: @tokyo + 6.months)
  end

  action :redeem, code: %w[LOCAL EAST TOKYO] do |code:|
    Coupon.redeem!(code)
  rescue Coupon::NotRedeemable
    # 다 쓴 쿠폰은 거절된다
  end

  always "쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다" do
    Coupon.find_by!(code: "LOCAL").expires_at == @issued + 6.months &&
      Coupon.find_by!(code: "EAST").expires_at == @eastern + 6.months &&
      Coupon.find_by!(code: "TOKYO").expires_at == @tokyo + 6.months
  end

  always "담아 둔 시각은 제 시간대를 그대로 안다" do
    @issued.zone == "EST" && !@issued.utc? && @eastern.time_zone.name == "Eastern Time (US & Canada)" &&
      @tokyo.utc_offset == 32_400 && @tokyo.zone.nil?
  end
end
