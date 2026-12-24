# 심은 버그 06: 메일을 보낼 때 "지금도 그 방의 구성원인가"를 다시 보지 않음. 내보내진 사람이 그 방의 말을 메일로 받는다.
# 시간은 Rails 테스트의 travel로 보낸다.
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers
R = Reenact

R.scene("말하고, 알림이 만들어지고, 내보내고, 16분 뒤에 메일을 돌린다") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
  room.memberships.update_all(involvement: "everything")
  room.messages.create!(creator: admin, body: "word1", client_message_id: "m1")
  R.work("EmailNotification::CreateJob")
  room.memberships.revoke_from(jz)

  travel 16.minutes
  EmailNotification.deliver_all
  R.work_all
  travel_back

  mails = ActionMailer::Base.deliveries.map { |mail| [ mail.to, mail.text_part.body.to_s[/word1/] ] }
  puts "        구성원인가: #{room.users.include?(jz)}; 나간 메일: #{mails.inspect}"
  ("구성원이 아닌 jz에게 방의 말이 메일로 갔다: #{mails.inspect}" if mails.any?)
end
R.finish
