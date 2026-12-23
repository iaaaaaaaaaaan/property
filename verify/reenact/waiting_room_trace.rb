# Proven이 찾은 반례의 걸음(arrive, call_next, close)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로 걸음마다 그 앞에서 1초를 기다리고, 시계를 맞춘 실행이면 그 초가 되기를 기다렸다가 시작한다.
require_relative "support"

Reenact.empty!(Patient)
known = [
  "먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다",
  "문을 닫는 세계에서도, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다",
  "기다리는 걸음이 있는 세계에서, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다"
]
abort "모르는 성질: #{Reenact.property}" unless known.include?(Reenact.property)
waits = Reenact.recipe.any? { |step| step["action"] == "wait" }
abort "걸음마다 1초를 두고 찾은 반례도, 기다리는 걸음이 든 반례도 아닙니다" unless Reenact.manner["kind"] == "apart" || waits
Reenact.start
closed = false
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "arrive" then Patient.arrive! unless closed
  when "call_next" then Patient.call_next!
  when "wait" then sleep 1 # (증명에 적힌 그대로: travel 1.second)
  when "close" then closed = true # (그 뒤로는 아무도 오지 않는다. 지나간 한 시간은 이 반례와 상관이 없다)
  else abort "모르는 행동: #{step["action"]}"
  end
end
called = Patient.where(status: "called").maximum(:id).to_i
Reenact.done(Patient.where(status: "waiting").where("id < ?", called).exists?)
