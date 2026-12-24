# 심은 버그가 아니다. 고치지 않은 once-campfire에서: 어느 방에도 없는 사람이 검색 화면을 열면 예외(운영에서는 500)가 난다.
require_relative "support"
R = Reenact

R.scene("하나뿐인 방에서 내보내진 사람이 검색 화면을 연다") do
  R.account
  admin, jz = R.user("admin", role: :administrator), R.user("jz")
  room = Rooms::Closed.create_for({ name: "Designers", creator: admin }, users: [ admin, jz ])
  browser = R.browser(jz)
  browser.get "/searches"
  before = browser.response.status
  R.browser(admin).patch "/rooms/closeds/#{room.id}", params: { room: { name: "Designers" }, user_ids: [ admin.id ] }

  after = begin
    browser.get "/searches"
    browser.response.status
  rescue ActionView::Template::Error => error
    "#{error.cause.class}: #{error.message.lines.first.strip[0, 120]}"
  end
  puts "        내보내기 전 #{before}, 뒤 #{after}"
  ("방이 없는 사람의 검색 화면이 #{after}" if after != 200)
end
R.finish
