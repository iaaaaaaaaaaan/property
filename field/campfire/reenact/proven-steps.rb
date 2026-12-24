# Proven이 준 반례의 걸음을 앱의 코드와 HTTP 요청만으로 다시 밟는다. 증명 파일도 Proven도 쓰지 않고, 시작 상태도 앱의 길(create_for, 요청)로 만든다.
#   ./run.sh ../reenact/proven-steps.rb 01        (01~06은 bugs/의 그 버그가 있는 앱에서, U1~U4는 고치지 않은 앱에서 깨진다)
require_relative "support"
require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers
R = Reenact

def people = [ R.user("admin", role: :administrator), R.user("jz"), R.user("kevin") ]
def refused?(browser)
  yield
  browser.response.status == 404 || (browser.response.redirect? && browser.response.location == "http://once.campfire.test/")
rescue ActiveRecord::RecordNotFound
  true
end
def mailroom
  admin, jz = people.first(2)
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
  room.memberships.update_all(involvement: "everything")
  [ room, jz, ->(word) { room.messages.create!(creator: admin, body: word, client_message_id: word) } ]
end
def mailed = ActionMailer::Base.deliveries.flat_map { |mail| mail.text_part.body.to_s.scan(/word\d/) }

SCENES = {
  "01" => [ "일곱 방이 있을 때 ping(admin → jz)", lambda {
    all = people
    [ 3, 2, 1 ].each { |size| all.combination(size) { |users| Rooms::Direct.create_for({ creator: users.first }, users: users) } }
    browser = R.browser(all.first)
    browser.post "/rooms/directs", params: { user_ids: [ all.second.id ] }
    opened = Room.find(browser.response.location[/\d+\z/]).users.order(:id).pluck(:name)
    "admin과 jz의 방 대신 #{opened.inspect}의 방이 열렸다" unless opened == %w[ admin jz ]
  } ],
  "02" => [ "admin이 제 1:1 방의 주소로 Designers의 메시지를 부른다", lambda {
    admin, jz, kevin = people
    designers = Rooms::Closed.create_for({ name: "Designers", creator: jz }, users: [ jz, kevin ])
    direct = Rooms::Direct.create_for({ creator: admin }, users: [ admin, jz ])
    secret = designers.messages.create!(creator: jz, body: "designsecret", client_message_id: "m1")
    browser = R.browser(admin)
    turned = refused?(browser) { browser.get "/rooms/#{direct.id}/messages/#{secret.id}" }
    "admin이 구성원이 아닌 방의 말을 읽었다: #{browser.response.body[/designsecret/]}" unless turned
  } ],
  "03" => [ "로그인 → 재설정 링크로 (같은 비밀번호로) 재설정", lambda {
    jz = people.second
    link = jz.password_reset_token
    old = R.browser(jz)
    R.browser.patch Rails.application.routes.url_helpers.session_password_reset_path(link), params: { password: R::PASSWORD }
    old.get "/users/me/profile"
    "재설정 뒤에도 옛 브라우저가 #{old.response.status}으로 들어간다(세션 #{jz.sessions.count}개)" if old.response.status == 200 || jz.sessions.count != 1
  } ],
  "04" => [ "메시지 → 방 지우기 → Room::DestroyJob", lambda {
    admin, jz, _ = people
    room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
    Message.create!(room: room, creator: admin, body: "word1", client_message_id: "m1", imported: true)
    R.browser(admin).delete "/rooms/#{room.id}"
    R.work("Room::DestroyJob")
    left = [ Message.count, R.db.select_values("SELECT body FROM message_search_index"), ActionText::RichText.count ]
    "메시지 #{left[0]}개인데 색인에 #{left[1].inspect}, 본문 #{left[2]}개가 남았다" unless left == [ 0, [], 0 ]
  } ],
  "05" => [ "열린 방 지우기 → 새 사람 가입", lambda {
    admin = people.first
    room = Rooms::Open.create!(name: "All Talk", creator: admin)
    R.browser(admin).delete "/rooms/#{room.id}"
    newbie = R.user("newbie")
    "지운 방에 newbie가 들어왔다" if newbie.rooms.exists?(room.id)
  } ],
  "06" => [ "word1 → CreateJob → 내보내기 → 16분 → 메일", lambda {
    room, jz, speak = mailroom
    speak.call("word1")
    R.work("EmailNotification::CreateJob")
    room.memberships.revoke_from(jz)
    travel(16.minutes) { EmailNotification.deliver_all; R.work_all }
    "구성원이 아닌 jz에게 #{mailed.inspect}가 갔다" if mailed.any?
  } ],
  "U1" => [ "(차단된 동안 열린 방이 생긴 뒤) 해제", lambda {
    admin, jz, _ = people
    browser = R.browser(admin)
    browser.post "/users/#{jz.id}/ban"
    browser.post "/rooms/opens", params: { room: { name: "Announcements" } }
    browser.delete "/users/#{jz.id}/ban"
    missing = Rooms::Open.pluck(:name) - jz.reload.rooms.pluck(:name)
    "활성 사용자 jz(#{jz.status})가 #{missing.inspect}의 구성원이 아니다" if jz.active? && missing.any?
  } ],
  "U2" => [ "탈퇴 → 차단 요청", lambda {
    admin, jz, _ = people
    browser = R.browser(admin)
    browser.delete "/account/users/#{jz.id}"
    was = jz.reload.status
    browser.post "/users/#{jz.id}/ban"
    now = jz.reload.status
    "#{was} → #{now}" unless now == was
  } ],
  "U3" => [ "모두 내보낸 방 → 검색 화면", lambda {
    admin, jz, _ = people
    room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
    browser = R.browser(jz)
    R.browser(admin).patch "/rooms/closeds/#{room.id}", params: { room: { name: "Designers" } }
    begin
      browser.get "/searches"
      "상태 #{browser.response.status}" unless browser.response.status == 200
    rescue ActionView::Template::Error => error
      "#{error.cause.class}: #{error.message.lines.first.strip[0, 90]}"
    end
  } ],
  "U4" => [ "word1 → 읽음 → word2 → word1의 CreateJob → 16분 → 메일", lambda {
    room, jz, speak = mailroom
    speak.call("word1")
    jz.memberships.find_by(room: room).tap(&:present).disconnected
    speak.call("word2")
    R.work("EmailNotification::CreateJob") # 먼저 큐에 든 word1의 것
    travel(16.minutes) { jz.deliver_email_notifications }
    "이미 읽은 word1이 메일에 실렸다: #{mailed.inspect}" if mailed.include?("word1")
  } ]
}
SCENES.values_at(*(ARGV.presence || SCENES.keys)).each { |name, steps| R.scene(name) { R.account; steps.call } }
R.finish
