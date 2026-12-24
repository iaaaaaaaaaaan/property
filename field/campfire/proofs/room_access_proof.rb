# 방의 벽: 방 안의 말은 그 순간 그 방의 구성원만 읽는다. 관리자라도, 어제까지 구성원이었어도, 다른 방의 구성원이어도 아니다.
# 그리고 1:1 대화방의 구성원은 어떤 요청으로도 늘지 않는다.
require_relative "campfire_world"

class RoomAccessProof < Proven::Proof
  include CampfireWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    @kevin = create_person("kevin")
    # 모두가 있는 방 하나(FirstRun이 만드는 "All Talk"). 이 방은 고치지 않는다: 어느 방에도 없는 사람은 roomless_proof가 따로 본다.
    Rooms::Open.create!(name: "All Talk", creator: @admin)

    @designers = Rooms::Closed.create_for({ name: "Designers", creator: @jz }, users: [ @jz, @kevin ])
    @direct = Rooms::Direct.create_for({ creator: @admin }, users: [ @admin, @jz ])

    Message.create!(room: @designers, creator: @jz, body: "designsecret", client_message_id: "m1", imported: true)
    Message.create!(room: @direct, creator: @admin, body: "directsecret", client_message_id: "m2", imported: true)
    @changes = 0
  end

  # 방 화면, 메시지 목록, 검색: 읽는 세 길.
  action :read, reader: User, room: -> { walls } do |reader:, room:|
    secret = secret_of(room)

    as(reader) do
      refused = turned_away? { get room_messages_path(room) }
      assert_equal !member?(reader, room), refused, "메시지 목록"
      assert_includes response.body, secret if member?(reader, room)

      refused = turned_away? { get room_path(room) }
      assert_equal !member?(reader, room), refused, "방 화면"
      assert_includes response.body, secret if member?(reader, room)

      get searches_path, params: { q: secret }
      assert_response :success
      assert_equal member?(reader, room), response.body.include?("message__body"), "검색"
    end
  end

  # 메시지 하나를 어느 방의 주소로 부르든.
  action :open_message, reader: User, through: -> { walls }, message: Message do |reader:, through:, message:|
    as(reader) do
      refused = turned_away? { get room_message_path(through, message) }
      assert_equal !(member?(reader, through) && message.room_id == through.id), refused
    end
  end

  # 구성원이 아니면 올릴 수도 없다. (구성원이 올리는 것은 message_ledger_proof가 본다)
  action :intrude, writer: User, room: -> { walls } do |writer:, room:|
    unless member?(writer, room)
      as(writer) do
        assert_no_difference -> { Message.count } do
          assert turned_away? { post room_messages_path(room), params: { message: { body: "intruder", client_message_id: "x" } } }
        end
      end
    end
  end

  # 닫힌 방으로 바꾸기, 구성원 고치기.
  action :revise, actor: User, room: Room, members: [ %w[ jz ], %w[ admin jz kevin ] ] do |actor:, room:, members:|
    change(actor, room) do
      patch rooms_closed_path(room), params: { room: { name: room.name }, user_ids: User.where(name: members).ids }
    end
  end

  # 열린 방으로 바꾸기.
  action :open_up, actor: User, room: -> { walls } do |actor:, room:|
    change(actor, room) { patch rooms_open_path(room), params: { room: { name: room.name } } }
  end

  # 자격을 다시 줄 때마다 새 행(새 id)이 생겨서, 바꾼 횟수를 묶지 않으면 끝이 없다.
  bound "방의 구성을 두 번까지 바꾼다" do
    @changes <= 2
  end

  always "1:1 방의 구성원은 처음 그 두 사람이다" do
    @direct.memberships.pluck(:user_id).sort == [ @admin.id, @jz.id ].sort
  end

  always "1:1 방은 끝까지 1:1 방이다" do
    Room.where(id: @direct.id).pick(:type) == "Rooms::Direct"
  end

  sometimes "구성원이던 사람이 내보내진다" do
    !member?(@kevin, @designers)
  end

  sometimes "관리자가 닫힌 방에 들어온다" do
    member?(@admin, @designers)
  end

  sometimes "닫힌 방이 열린 방이 된다" do
    Room.where(id: @designers.id).pick(:type) == "Rooms::Open"
  end

  private
    def walls = Room.where(id: [ @designers.id, @direct.id ])

    def secret_of(room)
      room.id == @direct.id ? "directsecret" : "designsecret"
    end

    # 방을 고칠 수 있는 것은 구성원이면서 관리자이거나 만든 사람이다. 1:1 방은 아무도 이 길로 고치지 못한다.
    def change(actor, room)
      before = [ Room.order(:id).pluck(:id, :type, :name), Membership.order(:id).pluck(:id, :room_id, :user_id) ]
      as(actor) do
        refused = turned_away? { yield }

        if room.id == @direct.id || !member_before?(before, actor, room)
          assert refused
        elsif actor.administrator? || actor.id == room.creator_id
          assert_redirected_to room_url(room)
        else
          assert_response :forbidden
        end
      end
      after = [ Room.order(:id).pluck(:id, :type, :name), Membership.order(:id).pluck(:id, :room_id, :user_id) ]

      if room.id != @direct.id && member_before?(before, actor, room) && (actor.administrator? || actor.id == room.creator_id)
        @changes += 1
      else
        assert_equal before, after, "거절된 요청은 아무것도 바꾸지 않는다"
      end
    end

    def member_before?(before, actor, room)
      before.last.any? { |_, room_id, user_id| room_id == room.id && user_id == actor.id }
    end
end
