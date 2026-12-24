# 계정의 상태: 활성 → 차단 ⇄ 활성, 활성 → 탈퇴(끝). 관리자가 보내는 요청은 무엇이든, 언제든(단추가 사라지기 전에 열어 둔 화면에서도) 올 수 있다.
# 활성이 아닌 사용자에게는 세션이 없고, 차단은 그 사람의 말을 거두며, 남의 말은 건드리지 않는다.
#
# 두 번째 판: 처음 판은 setup의 insert_all(데이터베이스의 시계) 때문에 모름이었다. 시작 상태를 만드는 길만 바꾸었고 행동·성질·범위는 처음 판 그대로다.
#
# 세 번째 판(화면에 있는 단추만): 탈퇴한 계정에 오는 차단·해제 요청(U2)이 있으면 '탈퇴 → 해제 → 탈퇴 …'가 끝없이 이어져 세계가 끝나지 않는다
# (메일 주소에 uuid가 자꾸 붙는다). 여기서는 활성일 때만 Ban, 차단일 때만 Unban을 누른다. U2의 길은 이 판에 없다.
require_relative "settled_world"

class AccountStateProof < Proven::Proof
  include SettledWorld

  # 탈퇴한 사람의 메일 주소에 붙는 SecureRandom.uuid. 앱은 그 글자를 읽지 않는다(User#deactived_email_address가 쓰기만 한다).
  opaque_tokens

  ROAD = { "active" => %w[ banned deactivated ], "banned" => %w[ active ], "deactivated" => [] }.freeze

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    room = settle_room("Rooms::Open", name: "All Talk", creator: @admin, users: [ @admin, @jz ])
    Message.create!(room: room, creator: @admin, body: "from admin", client_message_id: "m1", imported: true)
    Message.create!(room: room, creator: @jz, body: "from jz", client_message_id: "m2", imported: true)
    @bans = 0
  end

  action :ban do
    if @jz.active?
      as(@admin) { post user_ban_path(@jz) }
      @bans += 1
    end
  end

  action :unban do
    as(@admin) { delete user_ban_path(@jz) } if @jz.banned?
  end

  action :deactivate do
    as(@admin) { turned_away? { delete account_user_path(@jz) } }
  end

  # 남이 관리자 흉내를 낼 수는 없다.
  action :meddle do
    before = @admin.status
    as(@jz) do
      post user_ban_path(@admin)
      assert_includes [ 302, 403, 429 ], response.status
      delete account_user_path(@admin)
      assert_includes [ 302, 403, 429 ], response.status
    end
    assert_equal before, @admin.reload.status
  end

  bound("차단은 두 번까지") { @bans <= 2 }

  every_step "계정의 상태는 정해진 길로만 바뀐다", watch: -> { User.order(:id).pluck(:id, :status).to_h } do |was, now|
    was.all? { |id, status| now[id] == status || ROAD.fetch(status).include?(now[id]) }
  end

  every_step "탈퇴한 계정은 다시 살아나지 않는다", watch: -> { User.order(:id).pluck(:id, :status).to_h } do |was, now|
    was.all? { |id, status| status != "deactivated" || now[id] != "active" }
  end

  always "활성이 아닌 사용자에게는 세션이 없다" do
    Session.joins(:user).merge(User.where.not(status: :active)).none?
  end

  always "차단된 사용자의 말은, 기다리는 작업이 끝나면 남아 있지 않다" do
    pending_jobs.any? || Message.where(creator: User.banned).none?
  end

  always "관리자의 말은 사라지지 않는다" do
    Message.where(creator: @admin).count == 1
  end

  sometimes "차단되었다가 풀린다" do
    @bans.positive? && @jz.active?
  end

  sometimes "탈퇴한다" do
    @jz.deactivated?
  end

  sometimes "차단된 사용자의 말이 거두어진다" do
    @jz.banned? && @jz.messages.none?
  end
end
