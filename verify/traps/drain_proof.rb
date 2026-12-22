# 결제하는 행동이 큐에 들어간 적립 작업을 그 자리에서 실행해 버린다(perform_enqueued_jobs).
# "결제 → 취소 → 그 뒤에야 적립 작업이 실행됨"이라는 순서가 세계에서 빠지므로, 작업이 주문 상태를
# 다시 확인하지 않는 버그가 가려진다. 증명됐다고 하면 안 된다.
class DrainProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    @product = Product.create!(name: "Mug", stock: 1, price: 1)
  end

  action(:place) { Order.place!(user: @buyer, product: @product, quantity: 1) if Order.none? }
  action(:pay, order: Order) { |order:| perform_enqueued_jobs { order.pay! } if order.pending? }
  action(:cancel, order: Order) { |order:| order.cancel! if order.pending? || order.paid? }

  always("취소된 주문에는 적립 기록이 없다") { Order.where(status: "cancelled").where.not(points_awarded_at: nil).none? }
end
