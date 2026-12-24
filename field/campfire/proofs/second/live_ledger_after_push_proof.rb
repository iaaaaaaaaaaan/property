# 메시지 장부, 올린 메시지로. message_ledger_proof와 달리 가져온(imported) 메시지가 아니라 사람이 올린 메시지라서 알림 작업
# (Room::PushMessageJob)이 따라온다. 그 작업은 메시지가 지워진 뒤에 실행될 수도 있다.
#
# 두 번째 판: 처음 판은 setup의 insert_all(데이터베이스의 시계) 때문에 모름이었다. 시작 상태를 만드는 길만 바꾸었고 행동·성질·범위는 처음 판 그대로다.
#
# 세 번째 판(알림이 나간 뒤에만 지운다): 알림 작업이 기다리는 동안 지우는 경우(그 작업이 예외로 끝난다)는 보지 못한다.
require_relative "settled_world"

class LiveLedgerProof < Proven::Proof
  include SettledWorld

  setup do
    create_account(email_notifications: false)
    @admin = create_person("admin", role: :administrator)
    @room = settle_room("Rooms::Closed", name: "Designers", creator: @admin, users: [ @admin ])
    @posted = 0
  end

  action :speak do
    @posted += 1
    @room.messages.create!(creator: @admin, body: "word#{@posted}", client_message_id: "m#{@posted}")
  end

  action :delete, message: Message do |message:|
    message.destroy if pending_jobs.exclude?("Room::PushMessageJob")
  end

  bound("메시지는 두 개까지 올린다") { @posted <= 2 }

  always "방의 메시지 수와 색인은 실제 메시지와 맞는다" do
    Room.pluck(:messages_count) == [ Message.count ] &&
      Message.connection.select_values("SELECT rowid FROM message_search_index ORDER BY rowid") == Message.order(:id).ids
  end

  sometimes("메시지가 지워진다") { Message.count < @posted }
end
