# bulk_proof.rb와 같은 증명이고, 두 행동을 적은 순서만 다르다.
class BulkSwappedProof < Proven::Proof
  setup do
    Order.place!(user: User.create!(name: "alice"), product: Product.create!(name: "Mug", stock: 5, price: 1200), quantity: 3).pay!
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue ShippingRule::Refused, Order::InvalidTransition
    # 거절해도 된다
  end

  # 안내 문구를 만든다. 아무것도 바꾸지 않는다.
  action :explain_limit do
    assert_equal 2, BulkRule::LIMIT
  end

  always "행동을 적은 순서가 달라도, 큰 주문은 배송되지 않는다" do
    Order.shipped.where("quantity > 2").none?
  end
end
