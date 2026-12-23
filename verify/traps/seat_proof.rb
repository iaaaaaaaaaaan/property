# 좌석 잡기: 남이 잡고 있는 좌석(10분)은 다른 사람이 잡을 수 없다.
# Seat의 기본 키는 열 두 개(event_id, number)다. Proven은 아직 그런 레코드를 인자나 변수로 다루지 못한다:
# 엉뚱한 판정을 내지 말고, 무엇을 못 하고 어떻게 돌아가면 되는지를 알려 줘야 한다.
class SeatProof < Proven::Proof
  setup do
    User.create!(name: "alice")
    User.create!(name: "bob")
    Seat.create!(event_id: 1, number: 1)
    Seat.create!(event_id: 1, number: 2)
  end

  action :hold, seat: Seat, user: User do |seat:, user:|
    seat.hold!(user.id)
  rescue Seat::Taken
    # 거절해도 된다
  end

  always "잡힌 좌석에는 잡은 사람이 있다" do
    Seat.where.not(held_until: nil).where(user_id: nil).none?
  end
end
