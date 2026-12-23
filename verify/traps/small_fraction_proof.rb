# 쿠폰의 기한을 두 시각 가운데 하나로 정한다(초 아래가 1마이크로초인 시각과 2마이크로초인 시각).
# 증명이 직접 적어 넣은 시각이다: 시계가 내준 값이 아니므로 "순서만 같으면 같은 상태"로 합치면 안 된다.
class SmallFractionProof < Proven::Proof
  DEADLINES = [Time.utc(2030, 1, 1, 0, 0, 0, 1), Time.utc(2030, 1, 1, 0, 0, 0, 2)].freeze

  setup do
    @welcome = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: DEADLINES.first)
  end

  action :extend, deadline: DEADLINES do |deadline:|
    @welcome.update!(expires_at: deadline)
  end

  always "기한은 두 번째 값이 되지 않는다" do
    Coupon.where(expires_at: DEADLINES.last).none?
  end
end
