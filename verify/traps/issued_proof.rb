# 쿠폰은 발급한 때부터 달력으로 여섯 달 동안 쓸 수 있다: 발급한 곳의 시각으로 여섯 달 뒤 같은 시각에 끝난다. 올바른 앱이다.
# 발급 시각은 서머타임이 있는 시간대(TZ=America/New_York)의 Time.now이고, setup이 변수에 담아 둔다. 그 시각은
# 다음 블록으로 넘어가서도 자기 시간대를 알아야 한다: 고정된 차이(-05:00)만 아는 시각이 되면 여섯 달 뒤가 한 시간 어긋난다.
class IssuedProof < Proven::Proof
  clock Time.utc(2027, 1, 15, 17)

  setup do
    @issued = Time.now
    Promotion.issue!("HALF", at: @issued)
  end

  action :redeem do
    Coupon.redeem!("HALF")
  rescue Coupon::NotRedeemable
    # 거절해도 된다
  end

  always "쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다" do
    Coupon.find_by!(code: "HALF").expires_at == @issued + 6.months
  end
end
