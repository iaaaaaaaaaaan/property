# Proven이 찾은 반례의 걸음(share, open, 미리보기 작업)을, Proven 없이 실제 앱에서 그대로 밟는다. 링크의 토큰은 실행할 때마다 새로
# 뽑히므로 보고서에 적힌 값은 여기에 없다: 보고서가 가리키는 자리에 이 실행에서 생긴 값을 넣고, 그 값을 받은 작업을 실행한다.
require_relative "support"

Reenact.empty!(ShareLink)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "링크는 한 번만 열린다"
Reenact.recipe.each do |step|
  if step["job"] then Reenact.work(step)
  elsif step.fetch("action") == "share" then ShareLink.create!
  elsif step.fetch("action") == "open" then ShareLink.open!(Reenact.given(step, "token"))
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(ShareLink.where("uses > 1").any?)
