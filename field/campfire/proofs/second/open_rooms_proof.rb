# 열린 방은 모두의 방이다. app/models/rooms/open.rb: "Rooms open to all users on the account. When a new user is added to the account,
# they're automatically granted membership." 그리고 지운 방에는 아무도 남지 않는다(작업이 실제로 지우기 전에도).
#
# 두 번째 판: 처음 판은 setup의 insert_all(데이터베이스의 시계) 때문에 모름이었다. 
# 방의 종류를 바꾸는 행동(open_up, close)은 늘 insert_all을 부르므로 뺐다. 차단된 동안 방이 열리는 경우는 unbanned_proof가 시작 상태로 본다.
require_relative "settled_world"

class OpenRoomsProof < Proven::Proof
  include SettledWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    settle_room("Rooms::Open", name: "All Talk", creator: @admin, users: [ @admin, @jz ])
    settle_room("Rooms::Closed", name: "Ops", creator: @admin, users: [ @admin ])
    @doomed = []  # 관리자가 지운 방
    @banned = []  # 한 번이라도 차단된 적이 있는 사용자
  end

  # 사용자 화면은 활성 사용자에게 Ban 단추를, 차단된 사용자에게 Unban 단추를 보여 준다. 여기서는 그 단추만 누른다.
  action :ban do
    if @jz.active? && @banned.empty?
      as(@admin) { post user_ban_path(@jz) }
      @banned = [ @jz.id ]
    end
  end

  action :unban do
    as(@admin) { delete user_ban_path(@jz) } if @jz.banned?
  end

  action :join do
    create_person("newbie") unless User.exists?(name: "newbie")
  end

  action :destroy_room, room: Room do |room:|
    if @doomed.empty?
      as(@admin) { delete room_path(room) }
      @doomed = [ room.id ]
    end
  end

  always "활성 사용자는 모두 모든 열린 방의 구성원이다" do
    missing_from_open_rooms(User.active.ids).empty?
  end

  always "차단된 적 없는 활성 사용자는 모두 모든 열린 방의 구성원이다" do
    missing_from_open_rooms(User.active.ids - @banned).empty?
  end

  always "지운 방에는 작업이 끝나기 전에도 구성원이 없다" do
    Membership.where(room_id: @doomed).none?
  end

  sometimes "방이 지워지는 동안 새 사람이 들어온다" do
    Room.where(id: @doomed).exists? && User.exists?(name: "newbie")
  end

  sometimes "지운 방이 정말 사라진다" do
    @doomed.any? && Room.where(id: @doomed).none?
  end

  private
    # 지우는 중인 방은 뺀다: 그 방에는 아무도 없어야 하고, 그것은 다른 성질이 묻는다.
    def missing_from_open_rooms(user_ids)
      Rooms::Open.where.not(id: @doomed).ids.product(user_ids) - Membership.pluck(:room_id, :user_id)
    end
end
