# Proven이 찾은 반례의 걸음을, Proven 없이 실제 앱에서 그대로 밟는다. 청구서의 id와 링크의 토큰은 실행할 때마다 새로 뽑히므로
# 보고서에 적힌 값은 여기에 없다: 보고서가 가리키는 자리(어느 표 몇 번째 행의 어느 열)에 이 실행에서 생긴 값을 넣는다.
require_relative "support"

Reenact.empty!(Invoice, ShareLink)
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "issue" then Invoice.create!(amount: 100)
  when "discount" then Invoice.find(Reenact.given(step, "invoice")).discount!
  when "share" then ShareLink.create!
  when "open" then ShareLink.open!(Reenact.given(step, "token"))
  else abort "모르는 행동: #{step["action"]}"
  end
end
violated =
  case Reenact.property
  when "금액은 음수가 되지 않는다" then Invoice.where("amount < 0").any?
  when "링크는 한 번만 열린다" then ShareLink.where("uses > 1").any?
  else abort "모르는 성질: #{Reenact.property}"
  end
Reenact.done(violated)
