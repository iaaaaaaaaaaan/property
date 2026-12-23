# Proven이 찾은 반례의 걸음(ship, explain_limit)을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Order, Product)
known = ["큰 주문은 배송되지 않는다", "행동을 적은 순서가 달라도, 큰 주문은 배송되지 않는다"]
abort "모르는 성질: #{Reenact.property}" unless known.include?(Reenact.property)
order = Order.place!(user: User.create!(name: "alice"), product: Product.create!(name: "Mug", stock: 5, price: 1200), quantity: 3)
order.pay!
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "explain_limit" then abort "LIMIT이 2가 아닙니다" unless BulkRule::LIMIT == 2
  when "ship"
    begin
      order.ship!
    rescue ShippingRule::Refused, Order::InvalidTransition
      # 거절해도 된다
    end
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Order.shipped.where("quantity > 2").exists?)
