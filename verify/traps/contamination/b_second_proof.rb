# 같은 함정 앱, 같은 세계인데 사용자를 만드는 순서만 다르다: 관리자 boss 의 id 는 1, buyer 는 2.
# 이 세계에서도 관리자 여부는 바뀌지 않으므로 메모이즈된 값은 언제나 DB와 같다(이 세계에서 앱은 올바르다).
# 앞 파일의 증명이 남긴 메모(관리자 id = 2)가 여기로 넘어오면, 없는 반례가 만들어진다.
class BSecondProof < Proven::Proof
  setup do
    User.create!(name: "boss", admin: true)
    buyer = User.create!(name: "buyer")
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1).pay!
  end

  action :ship, actor: User, order: Order do |actor:, order:|
    post session_path, params: { name: actor.name }
    post ship_order_path(order)
    assert_response :forbidden unless actor.admin?
  end
end
