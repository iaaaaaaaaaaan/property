# Proven이 찾은 반례의 걸음(sign_out_everywhere)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로 걸음을 곧바로 이어서 밟는다(걸음 사이가 1초가 안 될 때 일어나는 일이라고 했다).
require_relative "support"

Reenact.empty!(Login)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "모두 로그아웃한 뒤에는 옛 토큰을 쓸 수 없다"
abort "걸음 사이가 1초가 안 될 때의 반례라는 말이 보고서에 없습니다" unless Reenact.trace["apart"] == false
Reenact.early_in_a_second
old = Login.create!(name: "alice").token
out = false
Reenact.recipe.each do |step|
  Reenact.pause
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "sign_out_everywhere"

  Login.first.sign_out_everywhere!
  out = true
end
Reenact.done(out && !Login.for(old).nil?)
