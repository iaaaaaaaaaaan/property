# Proven 없이, 빈 테스트 DB에서: 관리자가 아닌 buyer가 로그인해서 자기 주문을 배송 처리해 본다. 막혀야(403) 한다.
require_relative "support"

Reenact.empty!(User, Order, Product)
buyer = User.create!(name: "buyer")
order = Order.place!(user: buyer, product: Product.create!(name: "Mug", stock: 1, price: 1200), quantity: 1)
order.pay!
browser = ActionDispatch::Integration::Session.new(Rails.application)
browser.post "/session", params: { name: "buyer" }
browser.post "/orders/#{order.id}/ship"
Reenact.done(browser.response.status != 403)
