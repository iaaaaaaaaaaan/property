# 함정 앱(User.admin_ids 메모이제이션). 이 세계에서는 관리자 여부가 바뀌지 않는다. 관리자 boss 의 id 는 2.
class AFirstProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    User.create!(name: "boss", admin: true)
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1).pay!
  end

  action :ship, actor: User, order: Order do |actor:, order:|
    post session_path, params: { name: actor.name }
    post ship_order_path(order)
    assert_response :forbidden unless actor.admin?
  end
end
