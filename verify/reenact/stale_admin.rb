# Proven을 쓰지 않고 실제 앱에 요청을 차례로 보낸다: 관리자였던 사람이 관리자에서 내려온 뒤에도
# 배송 처리 요청이 통과하는가(통과하면 프로세스 어딘가에 예전 관리자 목록이 남아 있는 것이다).
require_relative "support"

Reenact.empty!(User, Order, Product)
buyer = User.create!(name: "buyer")
User.create!(name: "boss", admin: true)
product = Product.create!(name: "Mug", stock: 1, price: 1200)
order = Order.place!(user: buyer, product: product, quantity: 1)
order.pay!

ship = lambda do
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.post "/session", params: { name: "buyer" }
  abort "로그인 실패" unless browser.response.status == 204
  browser.post "/orders/#{order.id}/ship"
  browser.response.status
end

buyer.update!(admin: true)
abort "관리자인데 거절당했습니다" if ship.call == 403
buyer.update!(admin: false)
Reenact.done(ship.call != 403)
