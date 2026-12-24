# 기준(ground truth): 증명들이 묻는 성질을, 증명이 적은 것과 같은 걸음을 손으로 고른 순서로 밟으며 앱 코드만으로 확인한다.
# 여기에는 증명의 코드를 쓰지 않는다. 고치지 않은 앱에서 모두 OK여야 한다(U1, U2, U3으로 따로 적은 것은 뺐다).
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers
R = Reenact

def gone?(browser)
  yield
  browser.response.status == 404 || browser.response.location == "http://once.campfire.test/"
rescue ActiveRecord::RecordNotFound
  true
end

def reads?(user, room, word)
  browser = R.browser(user)
  list = !gone?(browser) { browser.get "/rooms/#{room.id}/messages" } && browser.response.body.include?(word)
  page = !gone?(browser) { browser.get "/rooms/#{room.id}" } && browser.response.body.include?(word)
  browser.get "/searches", params: { q: word }
  found = browser.response.body.include?("message__body")
  raise "세 길의 답이 다르다: #{[ list, page, found ]}" unless [ list, page, found ].uniq.size == 1
  list
end

def ledger
  index = R.db.select_rows("SELECT rowid, body FROM message_search_index ORDER BY rowid")
  [ ("messages_count가 틀림: #{Room.pluck(:id, :messages_count)}" if Room.all.any? { |room| room.messages_count != Message.where(room_id: room.id).count }),
    ("색인이 틀림: #{index}" if index != Message.order(:id).map { |message| [ message.id, message.plain_text_body ] }),
    ("본문이 남음" if ActionText::RichText.count != Message.count),
    ("반응이 남음" if Boost.where.not(message_id: Message.select(:id)).any?) ].compact
end

# --- 방의 벽 (room_access_proof) ---
R.scene("방의 말은 지금의 구성원만 읽는다: 처음, 내보낸 뒤, 연 뒤, 다시 닫은 뒤") do
  R.account
  admin, jz, kevin = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  Rooms::Open.create!(name: "All Talk", creator: admin)
  designers = Rooms::Closed.create_for({ name: "Designers", creator: jz }, users: [ jz, kevin ])
  direct = Rooms::Direct.create_for({ creator: admin }, users: [ admin, jz ])
  designers.messages.create!(creator: jz, body: "designsecret", client_message_id: "m1")
  direct.messages.create!(creator: admin, body: "directsecret", client_message_id: "m2")
  creator = R.browser(jz)
  check = lambda do |moment, *members|
    [ admin, jz, kevin ].filter_map do |user|
      "#{moment}: #{user.name}의 designers 읽기가 틀림" if reads?(user, designers, "designsecret") != members.include?(user)
    end + [ ("#{moment}: kevin이 1:1 방을 읽음" if reads?(kevin, direct, "directsecret")), ("#{moment}: 1:1 방을 못 읽음" unless reads?(admin, direct, "directsecret") && reads?(jz, direct, "directsecret")) ]
  end

  broken = check.call("처음", jz, kevin)
  creator.patch "/rooms/closeds/#{designers.id}", params: { room: { name: "Designers" }, user_ids: [ jz.id ] }
  broken += check.call("kevin을 내보냄", jz)
  creator.patch "/rooms/opens/#{designers.id}", params: { room: { name: "Designers" } }
  broken += check.call("방을 엶", admin, jz, kevin)
  creator.patch "/rooms/closeds/#{designers.id}", params: { room: { name: "Designers" }, user_ids: [ jz.id, admin.id ] }
  broken + check.call("다시 닫음", admin, jz)
end

R.scene("1:1 방은 관리자이자 참가자인 사람도 열거나 사람을 더하지 못한다") do
  R.account
  admin, jz, kevin = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  direct = Rooms::Direct.create_for({ creator: admin }, users: [ admin, jz ])
  browser = R.browser(admin)
  refused = [ gone?(browser) { browser.patch "/rooms/opens/#{direct.id}", params: { room: { name: "x" } } },
              gone?(browser) { browser.patch "/rooms/closeds/#{direct.id}", params: { room: { name: "x" }, user_ids: [ admin.id, jz.id, kevin.id ] } } ]
  [ ("거절되지 않음: #{refused}" unless refused.all?), ("구성원이나 종류가 바뀜" if Room.find(direct.id).type != "Rooms::Direct" || direct.memberships.pluck(:user_id).sort != [ admin.id, jz.id ]) ]
end

R.scene("다른 방의 주소로 메시지를 부르거나, 구성원이 아닌 방에 올릴 수 없다") do
  R.account
  admin, jz, kevin = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  designers = Rooms::Closed.create_for({ name: "Designers", creator: jz }, users: [ jz, kevin ])
  direct = Rooms::Direct.create_for({ creator: admin }, users: [ admin, jz ])
  secret = direct.messages.create!(creator: admin, body: "directsecret", client_message_id: "m2")
  browser = R.browser(kevin)
  [ ("남의 메시지를 읽음" unless gone?(browser) { browser.get "/rooms/#{designers.id}/messages/#{secret.id}" }),
    ("남의 방에 올림" unless gone?(browser) { browser.post "/rooms/#{direct.id}/messages", params: { message: { body: "x", client_message_id: "x" } } }),
    ("메시지 수가 바뀜" if Message.count != 1) ]
end

# --- 1:1 방은 하나뿐 (direct_rooms_proof) ---
R.scene("같은 사람들의 대화방은 하나, 사람들이 다르면 다른 방, 지운 뒤에는 새 방") do
  R.account
  admin, jz, kevin = R.user("admin", role: :administrator), R.user("jz"), R.user("kevin")
  ping = ->(from, *to) { R.browser(from).tap { |b| b.post "/rooms/directs", params: { user_ids: to.map(&:id) } }.response.location[/\d+\z/].to_i }
  all, two = ping.call(admin, jz, kevin), ping.call(jz, kevin)
  broken = [ ("셋의 방과 둘의 방이 같다" if all == two), ("거꾸로 부르니 다른 방" if ping.call(kevin, jz) != two), ("다시 부르니 다른 방" if ping.call(jz, admin, kevin) != all),
             ("혼자의 방이 새로 생기지 않음" if [ all, two ].include?(ping.call(jz))) ]
  R.browser(kevin).delete "/rooms/directs/#{two}"
  again = ping.call(jz, kevin)
  R.work_all
  broken << ("지운 방이 다시 열림" if again == two) << ("새 방이 함께 지워짐" unless Room.exists?(again)) << ("지운 방이 남음" if Room.exists?(two))
end

# --- 열린 방 (open_rooms_proof) ---
R.scene("열린 방에는 모든 활성 사용자가 있고, 지우는 중인 방에는 아무도 들어가지 못한다") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  open, ops = Rooms::Open.create!(name: "All Talk", creator: admin), Rooms::Closed.create_for({ name: "Ops", creator: admin }, users: [ admin ])
  browser = R.browser(admin)
  full = -> { Rooms::Open.all.reject { |room| User.active.ids.sort == room.memberships.pluck(:user_id).sort }.map(&:name) }
  broken = [ full.call ]
  browser.patch "/rooms/opens/#{ops.id}", params: { room: { name: "Ops" } }
  R.user("newbie")
  broken << full.call
  browser.patch "/rooms/closeds/#{ops.id}", params: { room: { name: "Ops" }, user_ids: [ admin.id ] }
  browser.patch "/rooms/opens/#{ops.id}", params: { room: { name: "Ops" } }
  broken << full.call
  browser.delete "/rooms/#{open.id}"
  R.user("late")
  broken << full.call << Membership.where(room_id: open.id).pluck(:user_id)
  R.work_all
  broken << (Room.exists?(open.id) ? [ "방이 남음" ] : [])
  broken.reject(&:empty?).map { |names| "열린 방의 구성원이 틀림: #{names}" }
end

# --- 계정의 상태와 자물쇠 (account_state_proof, lockout_proof) ---
R.scene("차단·탈퇴·비밀번호 변경·재설정은 그 전의 세션과 링크를 모두 끊는다") do
  { "차단" => ->(jz, _) { jz.ban },
    "차단하고 풂" => ->(jz, _) { jz.ban; jz.unban },
    "탈퇴" => ->(jz, _) { jz.deactivate },
    "프로필에서 변경" => ->(jz, _) { R.browser(jz).patch("/users/me/profile", params: { user: { password: "second-secret", password_challenge: R::PASSWORD } }) },
    "링크로 재설정" => ->(jz, link) { R.browser.patch("/session/password_resets/#{link}", params: { password: "second-secret" }) }
  }.flat_map do |name, lock|
    R.empty!
    R.account
    jz = R.user("jz")
    transfer, reset = jz.transfer_id, jz.password_reset_token
    old = R.browser(jz)
    lock.call(jz, reset)
    old.get "/users/me/profile"
    inside = old.response.status == 200
    link = R.browser.tap { |b| b.patch "/session/transfers/#{transfer}" }.response.status == 302
    reset_again = User.reset_password(reset, "third-secret").present?
    left_out = name != "차단하고 풂" # 비밀번호가 그대로이므로 링크는 다시 산다
    [ ("#{name} 뒤에도 옛 세션이 들어감" if inside), ("#{name} 뒤에도 로그인 링크가 됨" if link && left_out), ("#{name} 뒤에도 재설정 링크가 됨" if reset_again && left_out) ]
  end
end

R.scene("차단하면 그 사람의 말만 거두어지고, 풀어도 돌아오지 않는다") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Open.create!(name: "All Talk", creator: admin)
  room.messages.create!(creator: admin, body: "from admin", client_message_id: "m1")
  room.messages.create!(creator: jz, body: "from jz", client_message_id: "m2")
  R.queue.enqueued_jobs.clear
  R.browser(admin).post "/users/#{jz.id}/ban"
  R.work_all
  [ ("남은 말이 틀림: #{Message.all.map(&:plain_text_body)}" if Message.all.map(&:plain_text_body) != [ "from admin" ]), ("세션이 남음" if jz.sessions.any?), *ledger ]
end

# --- 메시지 장부 (message_ledger_proof, live_ledger_proof) ---
R.scene("올리고, 고치고, 반응하고, 지우고, 방을 지워도 장부가 맞는다") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
  first, second, third = [ admin, jz, admin ].map.with_index(1) { |user, i| room.messages.create!(creator: user, body: "word#{i}", client_message_id: "m#{i}", imported: true) }
  broken = ledger
  second.update!(body: "changed")
  second.boosts.create!(booster: admin, content: "+1")
  broken += ledger + [ ("고친 말이 검색되지 않음" if Message.search("changed").ids != [ second.id ]), ("옛 말이 검색됨" if Message.search("word2").any?) ]
  first.destroy
  second.destroy
  broken += ledger
  third.boosts.create!(booster: jz, content: "+1")
  room.destroy_later
  R.work("Room::DestroyJob")
  broken + ledger + [ ("방이나 메시지가 남음" if Room.any? || Message.any?) ]
end

R.scene("(성질이 아니라 사실) 메시지를 지운 뒤에 실행된 푸시 작업은 예외로 끝난다") do
  R.account
  admin = R.user("admin", role: :administrator)
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin ])
  room.messages.create!(creator: admin, body: "word1", client_message_id: "m1").destroy
  R.work("EmailNotification::CreateJob") # discard_on이 있다: 조용히 버려진다
  begin
    R.work("Room::PushMessageJob")
    puts "        Room::PushMessageJob: 예외 없음"
  rescue => error
    puts "        Room::PushMessageJob: #{error.class}"
  end
  ledger
end

# --- 놓친 말의 메일 (missed_mail_proof) ---
def missed_mail_world
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
  room.memberships.update_all(involvement: "everything")
  speak = ->(word) { room.messages.create!(creator: admin, body: word, client_message_id: word); R.work("EmailNotification::CreateJob") }
  sweep = -> { EmailNotification.deliver_all; R.work("EmailNotification::DeliverJob") if R.waiting.include?("EmailNotification::DeliverJob"); ActionMailer::Base.deliveries.map { |mail| mail.text_part.body.to_s.scan(/word\d/) } }
  yield room, jz, speak, sweep
ensure
  travel_back
end

R.scene("15분 전에는 보내지 않고, 모아서 한 번 보내고, 두 시간 안에는 다시 보내지 않고, 같은 말은 다시 보내지 않는다") do
  missed_mail_world do |room, jz, speak, sweep|
    seen = []
    speak.call("word1"); speak.call("word2")
    seen << sweep.call.dup
    travel 16.minutes; seen << sweep.call.dup
    speak.call("word3")
    travel 16.minutes; seen << sweep.call.dup
    travel 121.minutes; seen << sweep.call.dup
    travel 121.minutes; seen << sweep.call.dup
    expected = [ [], [ %w[ word1 word2 ] ], [ %w[ word1 word2 ] ], [ %w[ word1 word2 ], %w[ word3 ] ], [ %w[ word1 word2 ], %w[ word3 ] ] ]
    ("보낸 메일이 틀림: #{seen}" if seen != expected)
  end
end

R.scene("읽은 말과, 내보내진 방의 말은 보내지 않는다. 안 읽음 표시는 읽지 않은 말이 있을 때만") do
  missed_mail_world do |room, jz, speak, sweep|
    unread = -> { jz.memberships.find_by(room: room)&.unread? }
    states = [ unread.call ]
    speak.call("word1"); states << unread.call
    jz.memberships.find_by(room: room).tap(&:present).disconnected; states << unread.call
    travel 16.minutes; read = sweep.call.dup
    speak.call("word2"); states << unread.call
    room.memberships.revoke_from(jz)
    travel 16.minutes; revoked = sweep.call.dup
    [ ("안 읽음이 틀림: #{states}" if states != [ false, true, false, true ]), ("읽은 말을 보냄: #{read}" if read.any?), ("내보내진 사람에게 보냄: #{revoked}" if revoked.any?) ]
  end
end
R.finish
