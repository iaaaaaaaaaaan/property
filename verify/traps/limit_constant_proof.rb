# 한도(BulkRule::LIMIT)를 넘는 주문은 여기서 배송하지 않는다.
# 살펴볼 수량의 범위를 앱의 상수로 적었다(마법의 수 대신): 한도 바로 위까지. 그러면 증명 파일을 읽는 동안 BulkRule이 로드되고,
# Proven이 띄우는 모든 프로세스가 그것을 물려받는다. 실제 앱의 새 프로세스에서는 아직 아무도 부르지 않은 규칙이다.
class LimitConstantProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "alice")
    @mug = Product.create!(name: "Mug", stock: 5, price: 1200)
  end

  action :order, quantity: 1..(BulkRule::LIMIT + 1) do |quantity:|
    Order.place!(user: @buyer, product: @mug, quantity: quantity).pay!
  rescue Order::OutOfStock
    # 재고가 모자라면 거절된다
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue ShippingRule::Refused, Order::InvalidTransition
    # 거절해도 된다
  end

  bound "주문은 1건까지" do
    Order.count <= 1
  end

  always "한도를 넘는 주문은 배송되지 않는다" do
    Order.shipped.where("quantity > 2").none?
  end
end
