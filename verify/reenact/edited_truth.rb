# Proven 없이, 실제 시계로: 문서를 만들고 바로 보면 "수정됨"이 아니고, 제목을 고친 뒤에 보면 "수정됨"이어야 한다.
require_relative "support"

Reenact.empty!(User, Document)
owner = User.create!(name: "owner")
document = Document.create!(owner: owner, title: "v1", body: "b", confidential: false)
browser = ActionDispatch::Integration::Session.new(Rails.application)
browser.post "/session", params: { name: "owner" }
abort "로그인 실패" unless browser.response.status == 204

browser.get "/documents/#{document.id}"
before = browser.response.parsed_body["edited"]
browser.patch "/documents/#{document.id}", params: { document: { title: "v2" } }
abort "고치기 실패" unless browser.response.status == 200
browser.get "/documents/#{document.id}"
after = browser.response.parsed_body["edited"]
Reenact.done(before != false || after != true)
