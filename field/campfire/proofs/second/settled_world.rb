# 두 번째 판의 도우미. 앱의 길(create_for, Rooms::Open.create!)은 Membership.insert_all로 구성원 행을 넣고, 그 행의 created_at·updated_at은
# 데이터베이스의 시계가 채운다. Proven은 그것을 모름으로 끝낸다. 여기서는 '시작 상태'의 같은 행을 모델로 하나씩 만든다(Ruby의 시계).
# 앱의 길이 만드는 행과 시각 말고는 같은지는 reenact/settled-world.rb가 Proven 없이 견준다.
# 잃는 것: 자격을 주는 길(grant_to) 자체는 이 판들이 실행하지 않는다.
require_relative "../campfire_world"

module SettledWorld
  include CampfireWorld

  private
    def settle_room(type, creator:, users:, **attributes)
      room = (type == "Rooms::Direct" ? Rooms::Direct : Rooms::Closed).create!(creator: creator, **attributes)
      users.each { |user| Membership.create!(room: room, user: user, involvement: room.default_involvement) }
      Room.where(id: room.id).update_all(type: type)
      Room.find(room.id)
    end
end
