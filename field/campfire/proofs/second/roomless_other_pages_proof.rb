# 어느 방에도 없는 사람: 닫힌 방에서 내보내지면 방이 하나도 없는 사람이 생긴다. 앱은 그런 사람을 예상한다(WelcomeController#show가
# rooms.any?를 본다). 그 사람도 화면을 열 수 있어야 한다.
#
# 두 번째 판: 처음 판은 setup의 insert_all(데이터베이스의 시계) 때문에 모름이었다. 
# 구성원을 다시 들이는 길은 뺐다(insert_all). 내보내기만 있다.
#
# 세 번째 판(검색 화면을 뺀 나머지): 검색 화면은 U3의 반례다. 나머지 네 화면은 어떤지 묻는다.
require_relative "settled_world"

class RoomlessProof < Proven::Proof
  include SettledWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    @room = settle_room("Rooms::Closed", name: "Designers", creator: @admin, users: [ @admin, @jz ])
  end

  # 관리자가 구성원 고치기 화면에서 아무도 고르지 않고 저장한다. 누구를 남기면 앱이 그 사람에게 insert_all을 부른다.
  action :empty_the_room do
    as(@admin) { patch rooms_closed_path(@room), params: { room: { name: "Designers" } } } if member?(@admin, @room)
  end

  action :kick_out do
    @room.memberships.revoke_from(@jz) if member?(@jz, @room)
  end

  action :visit, page: %w[ / /users/me/profile /users/me/sidebar /account/edit ] do |page:|
    as(@jz) do
      assert_nothing_raised { get page }
      assert_includes [ 200, 302 ], response.status
    end
  end

  sometimes("방이 하나도 없는 사람이 있다") { @jz.rooms.none? }
end
