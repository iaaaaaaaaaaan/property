# Proven 없이, 다른 일을 아무것도 하지 않은 프로세스에서: 규칙을 켜는 행을 만들고, 세 개짜리 주문을 배송 처리해 본다. 거절돼야 한다.
require_relative "support"

Reenact.empty!(User, Order, Product, RuleSetting)
RuleSetting.create!(name: "BulkRule", enabled: true)
Order.place!(user: User.create!(name: "alice"), product: Product.create!(name: "Mug", stock: 5, price: 1200), quantity: 3).pay!
begin
  Order.first.ship!
rescue ShippingRule::Refused, Order::InvalidTransition
  # 거절해도 된다
end
Reenact.done(Order.shipped.where("quantity > 2").exists?)
