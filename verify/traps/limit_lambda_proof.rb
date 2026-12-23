# 한도(BulkRule::LIMIT)를 넘는 주문은 여기서 배송하지 않는다.
# limit_constant_proof.rb를 보고서가 알려 준 대로 고쳤다: 수량의 범위를 -> { } 안에 넣어, 걸음을 고를 때 읽게 한다.
class LimitLambdaProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "alice")
    @mug = Product.create!(name: "Mug", stock: 5, price: 1200)
  end

  action :order, quantity: -> { 1..(BulkRule::LIMIT + 1) } do |quantity:|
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

  always "범위를 람다로 적어도, 한도를 넘는 주문은 배송되지 않는다" do
    Order.shipped.where("quantity > 2").none?
  end
end
