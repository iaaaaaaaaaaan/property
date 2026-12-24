# 놓친 말의 메일. 자리에 없는 구성원은 새 말이 있으면 '안 읽음'이 되고, 15분이 지나면 메일을 받는다. 두 시간에 한 번을 넘지 않고,
# 같은 말을 두 번 보내지 않고, 이미 읽은 말도, 더는 그 방의 구성원이 아닌 사람에게 그 방의 말도 보내지 않는다.
#
# 두 번째 판: 처음 판은 setup의 insert_all(데이터베이스의 시계) 때문에 모름이었다. 시작 상태를 만드는 길만 바꾸었고 행동·성질·범위는 처음 판 그대로다.
#
# 세 번째 판(한 마디): 말이 하나뿐이다. 두 말이 섞이는 경우(U4가 거기서 나온다)와 두 시간 안에 두 번째 말이 오는 경우는 보지 못한다.
require_relative "settled_world"

class MissedMailProof < Proven::Proof
  include SettledWorld

  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    @room = settle_room("Rooms::Closed", name: "Designers", creator: @admin, users: [ @admin, @jz ])
    @room.memberships.update_all(involvement: "everything")
    @posted = 0
    @read = 0        # jz가 여기까지 읽었다(메시지 번호)
    @mailed = []     # jz에게 메일로 나간 메시지 번호들
    @repeated, @reread, @leaked = [], [], [] # 그 가운데 두 번 나간 것, 이미 읽은 뒤에 나간 것, 구성원이 아닌데 나간 것
    @waits = 0
  end

  action :speak do
    @posted += 1
    @room.messages.create!(creator: @admin, body: "word#{@posted}", client_message_id: "m#{@posted}")
  end

  # 방을 열었다가 닫는다(PresenceChannel이 하는 일).
  action :look_in do
    if membership = @jz.memberships.find_by(room: @room)
      membership.present
      membership.disconnected
      @read = @posted
    end
  end

  action :kick_out do
    @room.memberships.revoke_from(@jz) if member?(@jz, @room)
  end

  action :wait, time: [ 16.minutes, 121.minutes ] do |time:|
    travel time
    @waits += 1
  end

  # EmailNotification.deliver_all이 고른 사람에게 하는 일. 메일의 내용을 보려고 작업 대신 직접 부른다.
  action :sweep do
    if EmailNotification.send(:due).pluck(:user_id).include?(@jz.id)
      before = ActionMailer::Base.deliveries.size
      @jz.deliver_email_notifications
      mails = ActionMailer::Base.deliveries.drop(before)
      assert_operator mails.size, :<=, 1

      if mail = mails.first
        words = mail.text_part.body.to_s.scan(/word(\d+)/).flatten.map(&:to_i)
        assert_equal [ "jz@example.com" ], mail.to
        @repeated |= words & @mailed
        @reread |= words.select { |number| number <= @read }
        @leaked |= words unless member?(@jz, @room)
        @mailed |= words
      end
    end
  end

  bound("말은 한 번, 기다림은 두 번까지") { @posted <= 1 && @waits <= 2 }

  always "자리에 없는 구성원에게 읽지 않은 말이 있으면, 그리고 그때만 안 읽음 표시가 있다" do
    unread = @jz.memberships.where(room: @room).pick(:unread_at)
    !member?(@jz, @room) || unread.present? == (@posted > @read)
  end

  always "이미 읽은 방의 알림은 메일을 기다리지 않는다" do
    @posted > @read || EmailNotification.none?
  end

  always("같은 말을 두 번 보내지 않는다") { @repeated.empty? }
  always("더는 구성원이 아닌 방의 말을 보내지 않는다") { @leaked.empty? }

  # app/models/email_notification.rb: "members away from the room and involved in everything or mentioned, unless they read it before this ran"
  always("이미 읽은 말을 보내지 않는다") { @reread.empty? }

  every_step "메일은 두 시간에 한 번을 넘지 않는다", watch: -> { User.where(id: @jz.id).pick(:email_notified_at) } do |was, now|
    was.nil? || was == now || now - was >= 2.hours
  end

  sometimes("메일이 나간다") { @mailed.any? }
  sometimes("내보내진 사람에게 알림이 남아 있다") { !member?(@jz, @room) && EmailNotification.exists? }
end
