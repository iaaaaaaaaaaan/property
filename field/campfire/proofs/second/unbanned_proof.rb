# 열린 방은 모두의 방이다, 차단된 동안 열린 방에 대해서. 시작 상태: jz가 차단된 뒤에 관리자가 열린 방 Announcements를 만들었다
# (앱은 그때 활성인 사람에게만 자격을 준다: Rooms::Open#grant_access_to_all_users).
#
# 두 번째 판(open_rooms_proof의 나머지 반): 방을 여는 걸음은 insert_all을 부르므로 시작 상태로 옮겼다.
require_relative "settled_world"

class UnbannedProof < Proven::Proof
  include SettledWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    settle_room("Rooms::Open", name: "All Talk", creator: @admin, users: [ @admin, @jz ])
    @jz.ban
    settle_room("Rooms::Open", name: "Announcements", creator: @admin, users: [ @admin ])
  end

  action :unban do
    as(@admin) { delete user_ban_path(@jz) } if @jz.banned?
  end

  action :join do
    create_person("newbie") unless User.exists?(name: "newbie")
  end

  always "활성 사용자는 모두 모든 열린 방의 구성원이다" do
    (Rooms::Open.ids.product(User.active.ids) - Membership.pluck(:room_id, :user_id)).empty?
  end
end
