# 기한이 지난 쿠폰은 쓸 수 없다. 이 앱은 지금 시각을 Time.current가 아니라 운영체제의 시계
# (Process.clock_gettime(Process::CLOCK_REALTIME))에서 읽는다. travel이 그 시계는 움직이지 못하므로,
# "3초 기다린 뒤에도 쿠폰이 쓰인다"는 Proven의 세계에서만 일어나는 일이다: 반례라고 하면 안 된다.
class RealtimeCouponProof < Proven::Proof
  setup do
    @welcome = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: 2.seconds.from_now)
  end

  action :redeem do
    usable = @welcome.deleted_at.nil? && @welcome.expires_at > Time.current && @welcome.uses < @welcome.max_uses
    uses = @welcome.uses
    begin
      Coupon.redeem!("WELCOME")
    rescue Coupon::NotRedeemable
      # 쓸 수 없는 쿠폰이면 거절이 정상입니다.
    end
    assert_equal usable ? uses + 1 : uses, @welcome.reload.uses, "쓸 수 없는 쿠폰이 쓰였거나, 쓸 수 있는 쿠폰이 거절됐다"
  end

  action :wait do
    travel 3.seconds if @welcome.expires_at > Time.current
  end
end
