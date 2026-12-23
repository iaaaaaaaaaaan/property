# Proven이 찾은 반례의 걸음(relabel)을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Document)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "제목은 두 번째 값이 되지 않는다"
labels = ["2027-01-01 10:00:00.5", "2027-01-01 10:00:00.50"]
document = Document.create!(owner: User.create!(name: "owner"), title: labels.first, body: "new")
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "relabel"
  document.update_columns(title: step.fetch("args").fetch("title"))
end
Reenact.done(Document.where(title: labels.last).exists?)
