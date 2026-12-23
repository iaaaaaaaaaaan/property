# 두 개를 넘는 주문은 여기서 배송하지 않는다.
# 이 앱의 배송 규칙은 ShippingRule의 하위 클래스들이다(ShippingRule.subclasses). 아직 아무도 이름을 부르지 않은
# 규칙은 읽히지 않아서 규칙 목록에 없다. 이 증명은 ship보다 먼저 적힌 행동이 BulkRule을 부른다.
class BulkProof < Proven::Proof
  setup do
    Order.place!(user: User.create!(name: "alice"), product: Product.create!(name: "Mug", stock: 5, price: 1200), quantity: 3).pay!
  end

  # 안내 문구를 만든다. 아무것도 바꾸지 않는다.
  action :explain_limit do
    assert_equal 2, BulkRule::LIMIT
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue ShippingRule::Refused, Order::InvalidTransition
    # 거절해도 된다
  end

  always "큰 주문은 배송되지 않는다" do
    Order.shipped.where("quantity > 2").none?
  end
end
