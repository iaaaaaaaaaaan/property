# 심은 버그가 아니다. 고치지 않은 once-campfire에서: 알림을 만드는 작업이 밀리면, 이미 읽은 말이 "놓친 말" 메일에 실린다.
# EmailNotification.recipients_of는 "그 말을 읽었는가"가 아니라 "지금 그 방에 안 읽은 말이 있는가"(memberships.unread)를 본다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers
R = Reenact

run = lambda do |late|
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
  room.memberships.update_all(involvement: "everything")
  speak = ->(word) { room.messages.create!(creator: admin, body: word, client_message_id: word) }

  speak.call("word1")
  R.work("EmailNotification::CreateJob") unless late
  jz.memberships.find_by(room: room).tap(&:present).disconnected # jz가 방을 열어 word1을 읽고 닫는다
  speak.call("word2")
  R.work("EmailNotification::CreateJob") while R.waiting.include?("EmailNotification::CreateJob")

  travel 16.minutes
  EmailNotification.deliver_all
  R.work_all
  travel_back
  words = ActionMailer::Base.deliveries.flat_map { |mail| mail.text_part.body.to_s.scan(/word\d/) }
  puts "        메일에 실린 말: #{words.inspect}"
  ("이미 읽은 word1이 메일에 실렸다" if words.include?("word1"))
end

R.scene("작업이 제때 실행됨: word1 → 작업 → 읽음 → word2 → 작업") { run.call(false) }
R.scene("작업이 밀림: word1 → 읽음 → word2 → 두 작업") { run.call(true) }
R.finish
