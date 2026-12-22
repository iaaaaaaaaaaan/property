# Proven을 쓰지 않고, 브라우저 하나로 앱에 실제 HTTP 요청을 보내 반례의 걸음을 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Document)
owner = User.create!(name: "owner")
User.create!(name: "stranger")
diary = Document.create!(owner: owner, title: "Diary", body: "secret", confidential: true)

browser = ActionDispatch::Integration::Session.new(Rails.application) # 쿠키는 걸음에서 걸음으로 이어진다
me = nil
broken = false

Reenact.recipe.each do |step|
  case step.fetch("action")
  when "log_in"
    me = User.find(step.fetch("args").fetch("user").fetch("id"))
    browser.post "/session", params: { name: me.name }
    abort "로그인 실패" unless browser.response.status == 204
  when "log_out"
    browser.delete "/session"
    me = nil
  when "read"
    browser.get "/documents/#{diary.id}"
    expected = if me.nil? then 401 elsif me == owner then 200 else 404 end
    broken ||= browser.response.status != expected
  else abort "모르는 행동: #{step["action"]}"
  end
end

violated =
  case Reenact.property
  when "행동 read 안의 단언은 언제나 통과한다" then broken
  when "로그인한 사람만 문서 목록을 받는다"
    browser.get "/documents"
    browser.response.status != (me ? 200 : 401)
  else abort "모르는 성질: #{Reenact.property}"
  end
Reenact.done(violated)
