# 위의 '모름'이 권하는 대로(행마다 created_at·updated_at에 Time.current) 적으면 풀리는가. 앱의 코드가 아니라 같은 INSERT를 증명에서 직접 부른다.
class ClosedRoomWithTimesProof < Proven::Proof
  setup { @admin = User.create!(name: "admin", email_address: "admin@example.com") }
  action :open do
    if Room.none?
      room = Rooms::Closed.create!(name: "Designers", creator: @admin)
      Membership.insert_all([ { room_id: room.id, user_id: @admin.id, involvement: "mentions", created_at: Time.current, updated_at: Time.current } ])
    end
  end
  always("방에는 만든 사람이 있다") { Room.all.all? { |room| room.users.include?(@admin) } }
end
