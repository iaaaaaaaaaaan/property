# Proven 없이, 다른 일을 아무것도 하지 않은 프로세스에서: 세 개짜리 주문을 내고(order(quantity: 3)) 배송 처리해 본다. 거절돼야 한다.
require_relative "support"

Reenact.empty!(User, Order, Product)
buyer = User.create!(name: "alice")
mug = Product.create!(name: "Mug", stock: 5, price: 1200)
Order.place!(user: buyer, product: mug, quantity: 3).pay!
begin
  Order.first.ship!
rescue ShippingRule::Refused, Order::InvalidTransition
  # 거절해도 된다
end
Reenact.done(Order.shipped.where("quantity > 2").exists?)
