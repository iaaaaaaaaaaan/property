# '그 사람들의 방'을 찾는 쪽 절반(Rooms::Direct.find_for). 세 사람으로 만들 수 있는 일곱 방이 모두 이미 있고, 누가 누구를 부르든
# 있던 바로 그 방이 열려야 한다.
#
# 두 번째 판: 방을 새로 만드는 길(create_for)은 늘 insert_all을 부르므로 여기에는 없다. 두 번 만들지 않는다는 것, 지운 뒤 새로 여는 것은 보지 못한다.
require_relative "settled_world"

class DirectRoomsProof < Proven::Proof
  include SettledWorld

  setup do
    create_account
    @people = [ create_person("admin", role: :administrator), create_person("jz"), create_person("kevin") ]
    # 큰 방이 먼저다: 작은 방을 찾을 때 큰 방이 앞에 온다.
    [ 3, 2, 1 ].each { |size| @people.combination(size) { |users| settle_room("Rooms::Direct", creator: users.first, users: users) } }
    @seen = []
  end

  action :ping, from: User, to: [ %w[ jz ], %w[ kevin ], %w[ jz kevin ], [] ] do |from:, to:|
    as(from) do
      post rooms_directs_path, params: { user_ids: User.where(name: to).ids }
      room = Rooms::Direct.find(response.location[/\d+\z/])
      assert_equal (to | [ from.name ]).sort, room.users.pluck(:name).sort, "그 사람들만의 방이 열린다"
      @seen = (@seen | [ room.id ]).sort
    end
  end

  always "같은 사람들의 대화방은 하나뿐이다" do
    groups = Rooms::Direct.all.map { |room| room.memberships.pluck(:user_id).sort }
    groups.size == 7 && groups.uniq.size == 7
  end

  sometimes("일곱 방이 모두 열려 본다") { @seen.size == 7 }
end
