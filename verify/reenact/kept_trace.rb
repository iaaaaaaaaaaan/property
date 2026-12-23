# Proven이 찾은 반례의 걸음(edit, archive)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로 걸음마다 그 앞에서 1초를 기다린다.
require_relative "support"

model = { "보관해도 초안은 사라지지 않는다" => Draft, "보관해도 밑그림은 사라지지 않는다" => Sketch }.fetch(Reenact.property) { abort "모르는 성질: #{Reenact.property}" }
Reenact.empty!(Draft, Sketch)
abort "걸음마다 1초를 두고 찾은 반례가 아닙니다" unless Reenact.manner["kind"] == "apart"
Reenact.start
model.create!(title: "a")
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "edit" then model.find_by(id: 1)&.update!(title: step.fetch("args").fetch("title"))
  when "archive" then model.find_by(id: 1)&.archive!
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(model.count != 1)
