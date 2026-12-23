# 배송은 먼저 들어온 주문부터, 취소는 가장 나중 주문부터. 이 증명은 시계를 보내지 않는다(travel 없음).
# 앱이 "가장 오래된/최근 주문"을 SQL의 ORDER BY로 고르든 Ruby에서 created_at을 비교해 고르든 판정은 같아야 한다.
class RubyOrderProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    @mug = Product.create!(name: "Mug", stock: 2, price: 1200)
  end

  action :place_and_pay do
    Order.place!(user: @buyer, product: @mug, quantity: 1).pay!
  rescue Order::OutOfStock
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

  bound "주문은 2건까지" do
    Order.count <= 2
  end

  always "기다리는 결제 주문보다 나중에 들어온 주문이 먼저 배송되는 일은 없다" do
    waiting = Order.paid.minimum(:id)
    shipped = Order.shipped.maximum(:id)
    waiting.nil? || shipped.nil? || shipped < waiting
  end
end
