# Proven이 찾은 반례의 걸음(order, ship)을, Proven 없이, 다른 일을 아무것도 하지 않은 프로세스에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Order, Product)
known = [
  "범위를 람다로 적어도, 한도를 넘는 주문은 배송되지 않는다",
  "걸음 성질이 규칙을 불러도, 한도를 넘는 주문은 배송되지 않는다",
  "한도를 넘는 주문 가운데 배송된 것의 수"
]
abort "모르는 성질: #{Reenact.property}" unless known.include?(Reenact.property)
buyer = User.create!(name: "alice")
mug = Product.create!(name: "Mug", stock: 5, price: 1200)
Reenact.recipe.each do |step|
  args = step.fetch("args", {})
  case step["action"]
  when "order"
    begin
      Order.place!(user: buyer, product: mug, quantity: args.fetch("quantity")).pay!
    rescue Order::OutOfStock
      # 재고가 모자라면 거절된다
    end
  when "ship"
    begin
      Order.find(args.fetch("order").fetch("id")).ship!
    rescue ShippingRule::Refused, Order::InvalidTransition
      # 거절해도 된다
    end
  else abort "모르는 걸음: #{step.inspect}" unless step["job"] == "AwardPointsJob" # (포인트를 주는 작업은 배송과 상관이 없다)
  end
end
Reenact.done(Order.shipped.where("quantity > 2").exists?)
