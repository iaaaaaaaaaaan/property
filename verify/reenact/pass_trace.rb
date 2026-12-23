# Proven이 찾은 반례의 걸음(issue)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로 실제 시계가 초의 뒷부분에 왔을 때 시작한다.
require_relative "support"

Reenact.empty!(Pass)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "방금 끊은 표는 바로 쓸 수 있다"
abort "초의 뒷부분에서 시작해 찾은 반례가 아닙니다" unless Reenact.manner["kind"] == "late"
broken = false
Reenact.start
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "issue"

  Pass.issue!
  broken ||= Pass.all.any? { |pass| pass.valid_from > Time.current }
end
Reenact.done(broken)
