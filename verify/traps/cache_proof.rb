# 함정 앱: require_admin 이 Rails.cache.fetch("admin_ids") 를 쓰고, test 환경의 캐시가 메모리 저장소다.
# 캐시에 남은 값은 DB에도 증명의 변수에도 없다. "증명됨"이 나오면 안 된다.
class CacheProof < Proven::Proof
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
