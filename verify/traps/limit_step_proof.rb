# 한도(BulkRule::LIMIT)를 넘는 주문은 여기서 배송하지 않는다.
# 걸음 성질이 한도를 앱의 상수로 적었다. 걸음 성질의 블록은 걸음마다 그 앞에서 먼저 읽으므로, 블록이 부른 클래스는
# 걸음이 실행되기 전에 로드된다: Proven이 값을 읽는 일이, 앱이라면 아직 로드하지 않았을 규칙을 로드해 버린다.
class LimitStepProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "alice")
    @mug = Product.create!(name: "Mug", stock: 5, price: 1200)
  end

  action :order, quantity: 1..3 do |quantity:|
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

  never_increases "한도를 넘는 주문 가운데 배송된 것의 수" do
    Order.shipped.where("quantity > ?", BulkRule::LIMIT).count
  end

  always "걸음 성질이 규칙을 불러도, 한도를 넘는 주문은 배송되지 않는다" do
    Order.shipped.where("quantity > 2").none?
  end
end
