# Proven이 찾은 반례의 걸음(click_pay)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로: 시계가 보고서의 그 초가 되기를 기다렸다가 시작하고(분 안의 몇 초인지를 맞춘다), 걸음마다 그 앞에서 1초를 기다린다.
require_relative "support"

Reenact.empty!(Charge)
pinned = Reenact.property == "구간이 바뀌기 직전에 시작해도, 연달아 눌러도 한 번만 결제된다"
abort "모르는 성질: #{Reenact.property}" unless pinned || Reenact.property == "연달아 눌러도 한 번만 결제된다"
abort "시계를 맞춰 찾은 반례가 아닙니다" unless pinned || (Reenact.manner["kind"] == "apart" && Reenact.manner["starts_at"])
Charge.pay!(1) # (앱이 쓸 것을 미리 읽어 둔다. 실제 앱에서도 첫 요청 뒤로는 그렇다)
Charge.delete_all
# 시계를 맞춘 증명(clock 00:00:09)의 반례는, 실제 시계가 10초 구간이 끝나기 1초 전에 왔을 때 시작한다.
if pinned then sleep 0.005 until Time.now.sec % 10 == 9 && Time.now.usec < 300_000
else Reenact.start
end
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "click_pay" then Charge.pay!(100)
  when "wait" then sleep 1 # (증명에 적힌 그대로: travel 1.second)
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Charge.count > 1)
