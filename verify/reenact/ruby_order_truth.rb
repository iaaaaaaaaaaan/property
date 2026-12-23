# Proven 없이, 실제 시계로: 주문 둘을 넣고 결제한 뒤 가장 오래된 것을 배송하고, 주문 둘을 더 넣은 뒤 가장 최근 것을 취소한다.
# 앱이 순서를 지키지 않으면 violated.
require_relative "support"

Reenact.empty!(User, Product, Order)
buyer = User.create!(name: "buyer")
mug = Product.create!(name: "Mug", stock: 4, price: 1200)
first, second = Array.new(2) { Order.place!(user: buyer, product: mug, quantity: 1).tap(&:pay!) }
Order.ship_oldest!
shipped_out_of_order = !first.reload.shipped? || second.reload.shipped?
third, fourth = Array.new(2) { Order.place!(user: buyer, product: mug, quantity: 1) }
Order.cancel_latest!
cancelled_wrong_one = !fourth.reload.cancelled? || third.reload.cancelled?
Reenact.done(shipped_out_of_order || cancelled_wrong_one)
