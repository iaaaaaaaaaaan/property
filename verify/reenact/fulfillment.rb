# Proven을 쓰지 않고, 앱 코드만으로 반례의 걸음을 그대로 밟는다. 시계는 실제 시계다.
require_relative "support"

Reenact.empty!(User, Product, Order)
buyer = User.create!(name: "buyer")
mug = Product.create!(name: "Mug", stock: 2, price: 1200)
broken = Hash.new(false)

Reenact.recipe.each do |step|
  next Reenact.work(step) if step.key?("job")

  case step.fetch("action")
  when "place_and_pay"
    begin
      Order.place!(user: buyer, product: mug, quantity: 1).pay!
      sleep 0.005 # 두 주문은 같은 순간에 들어오지 않는다
    rescue Order::OutOfStock
    end
  when "ship_oldest"
    oldest = Order.paid.order(:id).first
    Order.ship_oldest!
    broken["ship_oldest"] ||= !oldest.reload.shipped? if oldest
  when "cancel_latest"
    newest = Order.where(status: %w[pending paid]).order(:id).last
    Order.cancel_latest!
    broken["cancel_latest"] ||= !newest.reload.cancelled? if newest
  else abort "모르는 행동: #{step["action"]}"
  end
end

violated =
  case Reenact.property
  when "행동 ship_oldest 안의 단언은 언제나 통과한다" then broken["ship_oldest"]
  when "행동 cancel_latest 안의 단언은 언제나 통과한다" then broken["cancel_latest"]
  when "기다리는 결제 주문보다 나중에 들어온 주문이 먼저 배송되는 일은 없다"
    waiting = Order.paid.minimum(:id)
    shipped = Order.shipped.maximum(:id)
    !(waiting.nil? || shipped.nil? || shipped < waiting)
  else abort "모르는 성질: #{Reenact.property}"
  end
Reenact.done(violated)
