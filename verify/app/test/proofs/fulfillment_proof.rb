# 배송 순서: 결제된 주문은 들어온 순서대로 나가고(먼저 온 주문이 먼저), 취소는 가장 최근 주문부터 한다.
class FulfillmentProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    @mug = Product.create!(name: "Mug", stock: 2, price: 1200)
  end

  action :place_and_pay do
    Order.place!(user: @buyer, product: @mug, quantity: 1).pay!
    travel 1.second # 두 주문이 같은 순간에 들어오지는 않습니다. 시계는 멈춰 있으므로 직접 보냅니다.
  rescue Order::OutOfStock
    # 재고가 없으면 주문이 거절되는 것이 정상입니다.
  end

  action :ship_oldest do
    oldest = Order.paid.order(:id).first
    Order.ship_oldest!
    assert oldest.reload.shipped?, "가장 오래 기다린 주문 ##{oldest.id}이 먼저 나가야 한다" if oldest
  end

  action :cancel_latest do
    newest = Order.where(status: %w[pending paid]).order(:id).last
    Order.cancel_latest!
    assert newest.reload.cancelled?, "가장 나중에 들어온 주문 ##{newest.id}이 취소되어야 한다" if newest
  end

  # 취소하면 재고가 돌아와 주문을 또 넣을 수 있으므로, 주문 세 건까지만 살펴봅니다.
  bound "주문은 3건까지" do
    Order.count <= 3
  end

  always "기다리는 결제 주문보다 나중에 들어온 주문이 먼저 배송되는 일은 없다" do
    waiting = Order.paid.minimum(:id)
    shipped = Order.shipped.maximum(:id)
    waiting.nil? || shipped.nil? || shipped < waiting
  end

  sometimes "두 주문이 모두 배송된다" do
    Order.shipped.count == 2
  end
end
