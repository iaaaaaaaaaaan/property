# Proven을 쓰지 않고, 먼저 로그인해 둔 브라우저 하나로 앱에 실제 HTTP 요청을 보내 반례의 걸음을 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Document)
owner = User.create!(name: "owner")
User.create!(name: "stranger")
Document.create!(owner: owner, title: "Diary", body: "secret", confidential: true)

browser = ActionDispatch::Integration::Session.new(Rails.application)
browser.post "/session", params: { name: "stranger" } # 낯선 사람으로 로그인
abort "로그인 실패" unless browser.response.status == 204
broken = false

Reenact.recipe.each do |step|
  document = Document.find(step.fetch("args").fetch("document").fetch("id"))
  case step.fetch("action")
  when "read"
    browser.get "/documents/#{document.id}"
    broken ||= browser.response.status == 200 if document.confidential?
  when "publish" then document.update!(confidential: false)
  else abort "모르는 행동: #{step["action"]}"
  end
end

abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "행동 read 안의 단언은 언제나 통과한다"
Reenact.done(broken)
