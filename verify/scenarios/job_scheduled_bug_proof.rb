class ProvenScenarioShipLaterJob < ActiveJob::Base
  def perform(order)
    order.update!(status: "shipped", shipped_at: Time.current) # 그 사이에 취소됐는지 보지 않는다
  end
end

# 한 시간 뒤에 발송하도록 예약해 두고, 그 사이에 주문을 취소한다. 예약된 작업이 취소된 주문을 발송한다.
# 걸음 사이에 시간이 얼마나 흐르든 일어나는 일이다: 반례에 '1초가 안 될 때'라는 말이 붙으면 안 된다.
class JobScheduledBugProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    mug = Product.create!(name: "Mug", stock: 1, price: 1)
    @order = Order.create!(user: buyer, product: mug, quantity: 1)
    @cancelled = false
  end

  action :ship_in_an_hour do
    ProvenScenarioShipLaterJob.set(wait: 1.hour).perform_later(@order) if pending_jobs.empty? && @order.reload.pending?
  end

  action :cancel do
    next unless @order.reload.pending?

    @order.cancel!
    @cancelled = true
  end

  always "취소한 주문은 발송되지 않는다" do
    !(@cancelled && @order.reload.shipped?)
  end
end
