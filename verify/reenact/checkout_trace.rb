# Proven이 찾은 반례의 걸음(pay)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다(대행사를 2초 동안 정말로 기다린다).
require_relative "support"

Reenact.empty!(Invoice, Charge)
case Reenact.property
when "paid인 청구서에는 결제 기록이 있다" then Invoice.create!(amount: 5)
when "(하나는 이미 낸 세계) paid인 청구서에는 결제 기록이 있다" then Checkout.pay(Invoice.create!(amount: 5))
else abort "모르는 성질: #{Reenact.property}"
end
Invoice.create!(amount: 7)
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "pay"

  Checkout.pay(Invoice.find(step.fetch("args").fetch("invoice").fetch("id")))
end
Reenact.done(Invoice.where(status: "paid").any? { |invoice| !invoice.charges.exists? })
