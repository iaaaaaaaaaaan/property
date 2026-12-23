# Proven 없이, 실제 시계로: 문서를 받아 ETag를 기억하고, 제목을 고친 뒤 그 ETag로 다시 받는다.
# 304를 받았는데 사본이 낡았으면 violated. (고치지 않고 다시 받으면 304여야 한다.)
require_relative "support"

Reenact.empty!(User, Document)
owner = User.create!(name: "owner")
document = Document.create!(owner: owner, title: "v1", body: "b", confidential: false)
browser = ActionDispatch::Integration::Session.new(Rails.application)
browser.post "/session", params: { name: "owner" }
abort "로그인 실패" unless browser.response.status == 204

browser.get "/documents/#{document.id}"
etag = browser.response.headers["ETag"]
browser.get "/documents/#{document.id}", headers: { "If-None-Match" => etag }
unchanged = browser.response.status
browser.patch "/documents/#{document.id}", params: { document: { title: "v2" } }
abort "고치기 실패" unless browser.response.status == 200
browser.get "/documents/#{document.id}", headers: { "If-None-Match" => etag }
stale = browser.response.status == 304
Reenact.done(unchanged != 304 || stale)
