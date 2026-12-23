# Proven이 찾은 반례의 걸음(step_down, ship)을, Proven 없이 브라우저 하나로 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Product, Order)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "행동 ship 안의 단언은 언제나 통과한다"
boss = User.create!(name: "boss", admin: true)
order = Order.place!(user: boss, product: Product.create!(name: "Mug", stock: 1, price: 1200), quantity: 1)
order.pay!
browser = ActionDispatch::Integration::Session.new(Rails.application)

broken = false
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "step_down" then boss.update!(admin: false)
  when "ship"
    browser.post "/session", params: { name: "boss" }
    browser.post "/orders/#{order.id}/ship"
    broken ||= browser.response.status != 403 unless boss.reload.admin?
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(broken)
