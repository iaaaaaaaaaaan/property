# bulk_proof.rb와 같은 세계에서, "주문이 배송까지 갈 수 있다"를 묻는다. 실제 앱에서는 갈 수 있다(새 프로세스의 첫 걸음이 ship일 때).
class BulkSometimesProof < Proven::Proof
  setup do
    Order.place!(user: User.create!(name: "alice"), product: Product.create!(name: "Mug", stock: 5, price: 1200), quantity: 3).pay!
  end

  action :explain_limit do
    assert_equal 2, BulkRule::LIMIT
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue ShippingRule::Refused, Order::InvalidTransition
    # 거절해도 된다
  end

  sometimes "주문이 배송까지 간다" do
    Order.shipped.exists?
  end
end
