# 1:1(과 여럿의) 대화방은 '그 사람들의 방' 하나뿐이다. app/models/rooms/direct.rb: "These act as a singleton, so a single set of users
# will always refer to the same direct room." 다른 사람이 낀 방이 열리면 사적인 말이 새어 나가고, 둘로 갈라지면 말을 잃는다.
require_relative "campfire_world"

class DirectRoomsProof < Proven::Proof
  include CampfireWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    @kevin = create_person("kevin")
    @opened = 0
  end

  action :ping, from: User, to: [ %w[ jz ], %w[ kevin ], %w[ jz kevin ], [] ] do |from:, to:|
    before = Rooms::Direct.count
    as(from) do
      post rooms_directs_path, params: { user_ids: User.where(name: to).ids }
      room = Rooms::Direct.find(response.location[/\d+\z/])
      assert_equal (to | [ from.name ]).sort, room.users.pluck(:name).sort, "그 사람들만의 방이 열린다"
    end
    @opened += 1 if Rooms::Direct.count > before
  end

  # 참가자는 누구나 방을 지울 수 있다. 참가자가 아니면 지울 수 없다.
  action :leave_for_good, actor: User, room: Rooms::Direct do |actor:, room:|
    members = room.memberships.order(:user_id).pluck(:user_id)
    left = member?(actor, room) ? [] : members
    as(actor) { delete rooms_direct_path(room) }
    assert_equal left, Membership.where(room_id: room.id).order(:user_id).pluck(:user_id)
  end

  bound("방을 세 번까지 새로 만든다") { @opened <= 3 }

  always "같은 사람들의 대화방은 하나뿐이다" do
    groups = Rooms::Direct.all.map { |room| room.memberships.pluck(:user_id).sort }.reject(&:empty?)
    groups.uniq.size == groups.size
  end

  every_step "대화방의 구성원은 바뀌지 않는다(방이 통째로 지워질 뿐이다)",
    watch: -> { Rooms::Direct.order(:id).map { |room| [ room.id, room.memberships.order(:user_id).pluck(:user_id) ] }.to_h } do |was, now|
    was.all? { |id, members| [ members, [], nil ].include?(now[id]) }
  end

  sometimes "둘의 방과 셋의 방이 함께 있다" do
    Rooms::Direct.all.map { |room| room.memberships.count }.to_set >= [ 2, 3 ].to_set
  end

  sometimes "지운 방의 사람들이 새 방을 연다" do
    Rooms::Direct.all.map { |room| room.memberships.count }.sort == [ 0, 2 ]
  end
end
