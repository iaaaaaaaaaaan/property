# seat_proof.rb에서 알려 준 대로: 레코드 대신 그 좌석을 가리키는 값(번호)을 인자로 준다.
class SeatNumbersProof < Proven::Proof
  setup do
    User.create!(name: "alice")
    User.create!(name: "bob")
    Seat.create!(event_id: 1, number: 1)
    Seat.create!(event_id: 1, number: 2)
  end

  action :hold, number: [1, 2], user: User do |number:, user:|
    Seat.find([1, number]).hold!(user.id)
  rescue Seat::Taken
    # 거절해도 된다
  end

  always "잡힌 좌석에는 잡은 사람이 있다" do
    Seat.where.not(held_until: nil).where(user_id: nil).none?
  end

  sometimes "두 좌석을 서로 다른 사람이 잡는다" do
    Seat.where.not(user_id: nil).distinct.count(:user_id) == 2
  end
end
