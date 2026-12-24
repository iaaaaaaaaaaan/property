# 메시지 장부: rooms.messages_count(트리거가 센다), 검색 색인(message_search_index, FTS5), 본문(action_text_rich_texts), 반응(boosts)은
# 언제나 messages와 맞는다. 지운 말이 검색에 남으면 사고이고, 있는 말이 검색에 없으면 잃어버린 말이다.
#
# 두 번째 판: 처음 판은 setup의 insert_all(데이터베이스의 시계) 때문에 모름이었다. 시작 상태를 만드는 길만 바꾸었고 행동·성질·범위는 처음 판 그대로다.
#
# 세 번째 판(한 개): 두 개짜리 세계는 600초 안에 끝나지 않았다. 모든 행동을 두되 메시지는 하나뿐이다. 메시지 둘이 섞이는 경우는 보지 못한다.
require_relative "settled_world"

class MessageLedgerProof < Proven::Proof
  include SettledWorld

  # 가져온 메시지(imported)는 알림 작업을 만들지 않는다. 그 밖의 길(색인, 수, 본문)은 올린 메시지와 같다.
  setup do
    create_account
    @admin = create_person("admin", role: :administrator)
    @jz = create_person("jz")
    @room = settle_room("Rooms::Closed", name: "Designers", creator: @admin, users: [ @admin, @jz ])
    @posted = 0
  end

  action :post_message, author: User do |author:|
    unless author.banned? || Room.where(id: @room&.id).none?
      @posted += 1
      Message.create!(room: @room, creator: author, body: "word#{@posted}", client_message_id: "m#{@posted}", imported: true)
    end
  end

  action :edit, message: Message do |message:|
    message.update!(body: "edited#{message.id}")
  end

  action :boost, message: Message do |message:|
    message.boosts.create!(booster: @admin, content: "+1") if message.boosts.none?
  end

  action :delete, message: Message do |message:|
    message.destroy
  end

  action :ban do
    @jz.ban if @jz.active?
  end

  action :destroy_room do
    @room.destroy_later if @room&.memberships&.any?
  end

  bound("메시지는 한 개만 올린다") { @posted <= 1 }

  always "방의 메시지 수(rooms.messages_count)는 실제 메시지의 수다" do
    Room.pluck(:id, :messages_count).to_h == Room.ids.index_with { |id| Message.where(room_id: id).count }
  end

  always "검색 색인에는 지금 있는 메시지가 지금의 본문으로, 하나씩만 있다" do
    indexed = Message.connection.select_rows("SELECT rowid, body FROM message_search_index ORDER BY rowid")
    indexed == Message.order(:id).map { |message| [ message.id, message.plain_text_body ] }
  end

  always "없는 메시지의 본문이나 반응이 남지 않는다" do
    ActionText::RichText.where(record_type: "Message").where.not(record_id: Message.select(:id)).none? &&
      Boost.where.not(message_id: Message.select(:id)).none?
  end

  always "검색해서 나오는 것은 지금의 본문이다" do
    Message.all.all? { |message| Message.search(message.plain_text_body).ids == [ message.id ] }
  end

  sometimes("고친 메시지가 있다") { Message.all.any? { |message| message.plain_text_body.start_with?("edited") } }
  sometimes("방이 메시지와 함께 사라진다") { @posted == 1 && Room.none? }
  sometimes("차단된 사람의 말이 사라진다") { User.banned.exists? && @posted == 1 && Message.none? && Room.exists? }
end
