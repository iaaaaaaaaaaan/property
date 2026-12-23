# Proven이 찾은 반례의 걸음(hold, let_it_lapse, confirm)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# let_it_lapse는 증명에 적힌 그대로 정말로 2초를 쉰다.
require_relative "support"

Reenact.empty!(Hold)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "한 좌석이 두 사람에게 확정되지 않는다"
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "hold" then Hold.take("A1", step.fetch("args").fetch("holder"))
  when "let_it_lapse" then sleep 2
  when "confirm" then Hold.find(step.fetch("args").fetch("hold").fetch("id")).confirm!
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Hold.where(seat: "A1", confirmed: true).count > 1)
