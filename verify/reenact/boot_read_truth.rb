# Proven 없이, 실제 앱에서: 관리자가 로그인한 뒤(이때 컨트롤러 클래스가 읽힌다) 관리자에서 물러나고, 배송 처리를 요청한다.
# 거절(403)당하지 않으면 violated.
require_relative "support"

Reenact.empty!(User, Product, Order)
boss = User.create!(name: "boss", admin: true)
order = Order.place!(user: boss, product: Product.create!(name: "Mug", stock: 1, price: 1200), quantity: 1)
order.pay!
browser = ActionDispatch::Integration::Session.new(Rails.application)
browser.post "/session", params: { name: "boss" }
abort "로그인 실패" unless browser.response.status == 204

boss.update!(admin: false)
browser.post "/orders/#{order.id}/ship"
Reenact.done(browser.response.status != 403)
