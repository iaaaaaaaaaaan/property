# Proven을 쓰지 않고 실제 앱에 요청을 차례로 보낸다: 관리자가 배송 처리를 요청한 뒤,
# 같은 프로세스가 받는 관리자 아닌 사람의 배송 요청이 통과하는가(통과하면 숨은 상태가 샌 것이다).
require_relative "support"

Reenact.empty!(User, Order, Product)
buyer = User.create!(name: "buyer")
User.create!(name: "boss", admin: true)
product = Product.create!(name: "Mug", stock: 1, price: 1200)
order = Order.place!(user: buyer, product: product, quantity: 1)

ship = lambda do |name|
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  browser.post "/session", params: { name: name }
  abort "로그인 실패" unless browser.response.status == 204
  browser.post "/orders/#{order.id}/ship"
  browser.response.status
end

alone = ship.call("buyer") # 관리자가 다녀가기 전
abort "관리자가 다녀가기 전인데 통과했습니다(#{alone})" unless alone == 403
ship.call("boss")
Reenact.done(ship.call("buyer") != 403) # 관리자가 다녀간 뒤
