# 앱의 Order.ship_oldest! 와 Order.cancel_latest! 는 주문을 만든 시각(created_at)으로 줄을 세운다.
# 이 증명은 시계를 보내지 않는다(travel 없음). Proven의 시계는 읽을 때마다 조금씩 흐르므로, 나중에 만든 주문은
# 실제 앱에서처럼 더 나중 시각을 갖는다. 그래서 시각으로 줄을 세우는 코드도 그대로 확인된다.
class TimeTiesProof < Proven::Proof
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

  always "만든 시각은 만든 순서대로다" do
    Order.order(:id).each_cons(2).all? { |earlier, later| earlier.created_at < later.created_at }
  end

  sometimes "두 주문이 모두 배송된다" do
    Order.shipped.count == 2
  end
end
