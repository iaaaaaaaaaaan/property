# SQLite 의 날짜 함수는 'subsec' 만 받아도, 'now' 를 값으로 받아도(SQL 문에는 ? 만 보인다) 데이터베이스의
# 시계를 읽는다. 그 시계는 Proven 이 멈춰 둔 시계를 따르지 않는다.
class SqlClockSubsecProof < Proven::Proof
  setup do
    @start = Time.current.to_i
    Coupon.create!(code: "WELCOME", expires_at: 1.day.from_now)
  end

  action :wait, days: -> { Time.current.to_i < @start + 4 * 86_400 ? [2] : [] } do |days:|
    travel days.days
  end

  action :sweep do
    Coupon.where("unixepoch(expires_at) < unixepoch('subsec')").delete_all
  end

  always "WELCOME 쿠폰은 지워지지 않는다(subsec)" do
    Coupon.exists?(code: "WELCOME")
  end
end

class SqlClockBoundProof < Proven::Proof
  setup do
    @start = Time.current.to_i
    Coupon.create!(code: "WELCOME", expires_at: 1.day.from_now)
  end

  action :wait, days: -> { Time.current.to_i < @start + 4 * 86_400 ? [2] : [] } do |days:|
    travel days.days
  end

  action :sweep do
    Coupon.where("expires_at < datetime(?)", "now").delete_all
    Coupon.connection.exec_delete("DELETE FROM coupons WHERE expires_at < datetime(?)", "sweep", ["now"])
  end

  always "WELCOME 쿠폰은 지워지지 않는다(값으로 받은 now)" do
    Coupon.exists?(code: "WELCOME")
  end
end
