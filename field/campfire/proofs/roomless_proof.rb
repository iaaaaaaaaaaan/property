# 어느 방에도 없는 사람: 닫힌 방에서 내보내지면 방이 하나도 없는 사람이 생긴다. 앱은 그런 사람을 예상한다(WelcomeController#show가
# rooms.any?를 본다). 그 사람도 화면을 열 수 있어야 한다.
require_relative "campfire_world"

class RoomlessProof < Proven::Proof
  include CampfireWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    @room = Rooms::Closed.create_for({ name: "Designers", creator: @admin }, users: [ @admin, @jz ])
  end

  action :revise, members: [ %w[ admin ], %w[ admin jz ] ] do |members:|
    before = @room.users.pluck(:name).sort
    unless before == members
      as(@admin) { patch rooms_closed_path(@room), params: { room: { name: "Designers" }, user_ids: User.where(name: members).ids } }
    end
  end

  action :visit, page: %w[ / /searches /users/me/profile /users/me/sidebar /account/edit ] do |page:|
    as(@jz) do
      assert_nothing_raised { get page }
      assert_includes [ 200, 302 ], response.status
    end
  end

  bound("구성원 자격은 네 번까지 생긴다") { Membership.maximum(:id).to_i <= 4 }

  sometimes("방이 하나도 없는 사람이 있다") { @jz.rooms.none? }
end
