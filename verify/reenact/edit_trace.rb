# Proven이 찾은 반례의 걸음(edit)을, Proven 없이 브라우저 하나로 실제 앱에서 그대로 밟는다. 시계는 실제 시계다.
# (심은 버그는 밀리초까지만 보여 준 시각을 마이크로초까지 적힌 시각과 견준다. 실제 시계가 마침 밀리초에 딱 떨어지는
#  천 번에 한 번은 버그가 드러나지 않으므로, 그런 때는 문서를 한 번 더 고쳐 놓고 시작한다.)
require_relative "support"

Reenact.empty!(User, Document)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "행동 edit 안의 단언은 언제나 통과한다"
owner = User.create!(name: "owner")
document = Document.create!(owner: owner, title: "v1", body: "b", confidential: false)
document.touch while (document.updated_at.usec % 1000).zero?
browser = ActionDispatch::Integration::Session.new(Rails.application)
browser.post "/session", params: { name: "owner" }
abort "로그인 실패" unless browser.response.status == 204

broken = false
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "edit"

  title = step.fetch("args").fetch("title")
  browser.get "/documents/#{document.id}"
  seen = browser.response.parsed_body["updated_at"]
  browser.patch "/documents/#{document.id}", params: { document: { title: title }, seen_updated_at: seen }
  broken ||= browser.response.status != 200 || document.reload.title != title
end
Reenact.done(broken)
