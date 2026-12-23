# Proven이 찾은 반례의 걸음(touch)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 걸음 사이에 시간이 흘러야 나타나는 반례이므로, 걸음마다 그 앞에서 실제로 기다린다(Reenact.pause).
require_relative "support"

Reenact.empty!(User, Document)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "고친 시각과 만든 시각은 같은 밀리초에 있다"
abort "걸음 사이에 둔 시간이 적혀 있지 않습니다" unless Reenact.trace["pauses"]
300.times { |number| User.create!(name: "member#{number}") }
document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "touch"
  Reenact.pause
  document.touch
end
document = Document.first
Reenact.done(document.updated_at.floor(3) != document.created_at.floor(3))
