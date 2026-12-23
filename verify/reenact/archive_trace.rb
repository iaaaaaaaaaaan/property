# Proven이 찾은 반례의 걸음(touch, archive)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 걸음 사이에 시간이 흘러야 나타나는 반례이므로, 걸음마다 그 앞에서 실제로 기다린다(Reenact.pause).
require_relative "support"

Reenact.empty!(User, Document)
known = ["보관해도 문서는 사라지지 않는다", "행동을 적은 순서가 달라도, 보관해도 문서는 사라지지 않는다"]
abort "모르는 성질: #{Reenact.property}" unless known.include?(Reenact.property)
abort "걸음 사이에 둔 시간이 적혀 있지 않습니다" unless Reenact.trace["pauses"]
document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "touch" then document.touch
  when "archive" then document.archive!
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Document.count != 1)
