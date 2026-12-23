# 두 개를 넘는 주문은 여기서 배송하지 않는다. 이 앱의 배송 규칙은 ShippingRule의 하위 클래스들이고, rule_settings 표에서 켜고 끈다.
# setup이 규칙을 켜는 행을 만든다: 그 행에는 클래스의 이름("BulkRule")이 문자열로 들어 있을 뿐이다.
# 이름이 적힌 행이 있다고 해서 실제 앱의 새 프로세스가 그 클래스를 로드해 두지는 않는다.
class RuleSettingProof < Proven::Proof
  setup do
    RuleSetting.create!(name: "BulkRule", enabled: true)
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

  always "규칙을 켜는 행이 있어도, 큰 주문은 배송되지 않는다" do
    Order.shipped.where("quantity > 2").none?
  end
end
