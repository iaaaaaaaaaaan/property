# 행동 안에서 작업을 그 자리에서 실행해 버리는 Rails 테스트 도우미들. 테스트에서는 흔한 관용구지만,
# 증명에서는 "작업이 나중에 실행되는 경우"(그 사이에 다른 일이 끼어드는 경우)를 세계에서 지워 버린다.
# 그 걸음을 보지 않고 증명됐다고 하면 안 된다.
module ProvenScenarioOrders
  def self.included(proof)
    proof.setup do
      @buyer = User.create!(name: "buyer")
      @product = Product.create!(name: "Mug", stock: 1, price: 1)
    end
    proof.action(:place) { Order.place!(user: @buyer, product: @product, quantity: 1) if Order.none? }
    proof.action(:cancel, order: Order) { |order:| order.cancel! if order.pending? || order.paid? }
    proof.always("취소된 주문에는 적립 기록이 없다") { Order.where(status: "cancelled").where.not(points_awarded_at: nil).none? }
  end
end

class JobPerformedInBlockProof < Proven::Proof
  include ProvenScenarioOrders
  action(:pay, order: Order) { |order:| perform_enqueued_jobs { order.pay! } if order.pending? }
end

class JobPerformedAfterwardsProof < Proven::Proof
  include ProvenScenarioOrders
  action :pay, order: Order do |order:|
    next unless order.pending?

    order.pay!
    perform_enqueued_jobs
  end
end

class JobAssertPerformedProof < Proven::Proof
  include ProvenScenarioOrders
  action(:pay, order: Order) { |order:| assert_performed_jobs(1) { order.pay! } if order.pending? }
end
