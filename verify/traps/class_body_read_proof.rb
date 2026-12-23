# 관리자가 아닌 사람은 배송 처리를 할 수 없다.
# 이 앱은 User 클래스가 읽힐 때 데이터베이스를 한 번 읽어 상수에 담아 둔다. 증명 파일을 읽는 동안 그 일이 일어나면,
# 상수에는 이 증명의 세계가 시작되기 전의 내용(테스트 DB에 남아 있던 행, 또는 빈 DB)이 담긴다.
class ClassBodyReadProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    Order.place!(user: buyer, product: Product.create!(name: "Mug", stock: 1, price: 1200), quantity: 1).pay!
  end

  action :ship, actor: User, order: Order do |actor:, order:|
    post session_path, params: { name: actor.name }
    post ship_order_path(order)
    assert_response :forbidden unless actor.admin?
  end

  always "관리자가 없으면 배송된 주문도 없다" do
    User.exists?(admin: true) || Order.shipped.none?
  end
end
