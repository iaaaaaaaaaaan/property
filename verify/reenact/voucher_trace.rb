# Proven이 찾은 반례의 걸음(use, use_late)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# use_late는 증명에 적힌 그대로 6초를 정말로 기다린다.
require_relative "support"

Reenact.empty!(Voucher)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "한 번만 쓸 수 있다"
Voucher.issue!
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "use" then Voucher.first.use!
  when "use_late"
    sleep 6
    Voucher.first.use!
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Voucher.first.uses > 1)
