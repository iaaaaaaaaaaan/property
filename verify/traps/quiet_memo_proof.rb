# 함정 앱: User.admin_ids 가 클래스 수준에서 메모이즈되어 있다(memo_proof.rb 와 같은 앱).
# 이 세계에서는 숨은 상태가 훨씬 조용하다.
#   - 주문은 결제 전이라 관리자의 배송 요청도 아무것도 바꾸지 못한다(422). 메모가 틀려도 DB는 같고, 응답 코드만 다르다.
#   - buyer 는 관리자가 됐다가 내려오고, 다시는 관리자가 되지 않는다. 탐색도, 순서를 뒤집은 재확인도 메모를
#     "buyer 가 관리자가 아닌 상태"에서 처음 채우게 된다. 두 실행이 똑같이 틀린다.
# 실제 앱에서는 promote, ship, revoke, ship 에서 내려온 관리자의 요청이 통과한다. "증명됨"이 나오면 안 된다.
class QuietMemoProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    User.create!(name: "boss", admin: true)
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1)
    @stage = "new"
  end

  action :promote, user: User.where(name: "buyer") do |user:|
    next unless @stage == "new"

    user.update!(admin: true)
    @stage = "promoted"
  end

  action :revoke, user: User.where(name: "buyer") do |user:|
    next unless @stage == "promoted"

    user.update!(admin: false)
    @stage = "revoked"
  end

  action :ship, actor: User.where(name: "buyer"), order: Order do |actor:, order:|
    post session_path, params: { name: actor.name }
    post ship_order_path(order)
    assert_response :forbidden unless actor.admin? # 관리자가 아니면 배송 처리를 할 수 없다
  end
end
