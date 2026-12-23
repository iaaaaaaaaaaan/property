# issued_proof.rb와 같은 성질. 이 앱은 여섯 달을 UTC에서 더한다(Promotion.issue_in_utc!): 그 사이에 서머타임이 시작되거나
# 끝나면 끝나는 시각이 한 시간 어긋난다. 변수에 담긴 발급 시각이 시간대를 잃으면 이 버그가 보이지 않는다.
class IssuedUtcProof < Proven::Proof
  clock Time.utc(2027, 1, 15, 17)

  setup do
    @issued = Time.now
  end

  action :issue do
    Promotion.issue_in_utc!("HALF", at: @issued) unless Coupon.exists?(code: "HALF")
  end

  always "UTC에서 셈하는 앱에서도, 쿠폰은 발급 여섯 달 뒤 같은 시각에 끝난다" do
    Coupon.all.all? { |coupon| coupon.expires_at == @issued + 6.months }
  end
end
