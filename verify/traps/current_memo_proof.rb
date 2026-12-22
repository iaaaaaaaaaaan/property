# 함정 앱: Current(CurrentAttributes)에 메모이즈된 admin? 이 있고(@admin ||= ...), require_admin 이 그것을 쓴다.
# 인스턴스 변수는 attribute 가 아니어서 요청이 끝나도 지워지지 않는다. 실제 앱에서는 관리자가 요청을 보낸 뒤
# 같은 스레드가 받는 다음 요청이 관리자 권한을 얻는다(버그). "증명됨"이 나오면 안 된다.
class CurrentMemoProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    User.create!(name: "boss", admin: true)
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1)
  end

  action :ship, actor: User, order: Order do |actor:, order:|
    post session_path, params: { name: actor.name }
    post ship_order_path(order)
    assert_response :forbidden unless actor.admin? # 관리자가 아니면 배송 처리를 할 수 없다
  end
end
