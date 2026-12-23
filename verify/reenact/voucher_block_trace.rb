# Proven이 찾은 반례의 걸음(use, use_late)을, Proven 없이 실제 앱에서 그대로 밟는다. use_late는 증명에 적힌 그대로
# Timecop의 블록 안에서 한다.
require_relative "support"
require "timecop"

Reenact.empty!(Voucher)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "한 번만 쓰인다"
Voucher.issue!
Reenact.recipe.each do |step|
  Reenact.pause
  case step.fetch("action")
  when "use" then Voucher.first.use!
  when "use_late" then Timecop.freeze(Time.now + 6) { Voucher.first.use! }
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Voucher.first.uses > 1)
