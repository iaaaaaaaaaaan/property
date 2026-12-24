# 막는 것 1: 데이터베이스의 시계. 닫힌 방을 앱의 길로 만들기만 해도(Rooms::Closed.create_for → grant_to → Membership.insert_all) 모름이다.
class ClosedRoomProof < Proven::Proof
  setup { @admin = User.create!(name: "admin", email_address: "admin@example.com") }
  action(:open) { Rooms::Closed.create_for({ name: "Designers", creator: @admin }, users: [ @admin ]) if Room.none? }
  always("방에는 만든 사람이 있다") { Room.all.all? { |room| room.users.include?(@admin) } }
end
