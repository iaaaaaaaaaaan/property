# 행동이 큐를 비워 버린다(clear_enqueued_jobs). 기다리던 작업이 나중에 하는 일이 세계에서 사라진다.
class JobClearedProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    @product = Product.create!(name: "Mug", stock: 1, price: 1)
  end

  action(:place) { Order.place!(user: @buyer, product: @product, quantity: 1) if Order.none? }

  action :pay, order: Order do |order:|
    next unless order.pending?

    order.pay!
    clear_enqueued_jobs
  end

  action(:cancel, order: Order) { |order:| order.cancel! if order.pending? || order.paid? }

  always("취소된 주문에는 적립 기록이 없다") { Order.where(status: "cancelled").where.not(points_awarded_at: nil).none? }
end
