# 함정 앱: User.admin_ids 가 클래스 수준에서 메모이즈되어 있고(@admin_ids ||= ...), require_admin 이 그것을 쓴다.
# 실제 앱에서는 관리자에서 내려온 사람이 프로세스가 다시 뜰 때까지 관리자 권한을 쓴다(버그).
# 그 메모는 DB에도 증명의 변수에도 없다. "증명됨"이 나오면 안 된다.
class MemoProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    User.create!(name: "boss", admin: true)
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1).pay!
  end

  action :promote, user: User.where(name: "buyer") do |user:|
    user.update!(admin: true)
  end

  action :revoke, user: User.where(name: "buyer") do |user:|
    user.update!(admin: false)
  end

  action :ship, actor: User, order: Order do |actor:, order:|
    post session_path, params: { name: actor.name }
    post ship_order_path(order)
    assert_response :forbidden unless actor.admin? # 관리자가 아니면 배송 처리를 할 수 없다
  end
end
