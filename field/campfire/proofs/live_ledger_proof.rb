# 메시지 장부, 올린 메시지로. message_ledger_proof와 달리 가져온(imported) 메시지가 아니라 사람이 올린 메시지라서 알림 작업
# (Room::PushMessageJob)이 따라온다. 그 작업은 메시지가 지워진 뒤에 실행될 수도 있다.
require_relative "campfire_world"

class LiveLedgerProof < Proven::Proof
  include CampfireWorld

  setup do
    create_account(email_notifications: false)
    @admin = create_person("admin", role: :administrator)
    @room = Rooms::Closed.create_for({ name: "Designers", creator: @admin }, users: [ @admin ])
    @posted = 0
  end

  action :speak do
    @posted += 1
    @room.messages.create!(creator: @admin, body: "word#{@posted}", client_message_id: "m#{@posted}")
  end

  action :delete, message: Message do |message:|
    message.destroy
  end

  bound("메시지는 두 개까지 올린다") { @posted <= 2 }

  always "방의 메시지 수와 색인은 실제 메시지와 맞는다" do
    Room.pluck(:messages_count) == [ Message.count ] &&
      Message.connection.select_values("SELECT rowid FROM message_search_index ORDER BY rowid") == Message.order(:id).ids
  end

  sometimes("메시지가 지워진다") { Message.count < @posted }
end
