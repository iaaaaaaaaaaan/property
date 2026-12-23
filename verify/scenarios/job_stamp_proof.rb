class ProvenScenarioStampJob < ActiveJob::Base
  def perform(order, _stamp)
    order.update!(status: "shipped")
  end
end

# 작업의 인자에 시각으로 만든 글자("10:00:00")가 있다. 반례의 걸음을 1초씩 두고 다시 실행하면 그 글자가 달라서, 반례에
# 적힌 그 작업은 큐에 없다(같은 일을 하는 다른 작업이 있다). 그러니 "1초를 두면 일어나지 않는다"고 말할 수 없다.
class JobStampProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    mug = Product.create!(name: "Mug", stock: 1, price: 1)
    @order = Order.create!(user: buyer, product: mug, quantity: 1)
  end

  action :request_shipping do
    ProvenScenarioStampJob.perform_later(@order, Time.current.strftime("%H:%M:%S")) if pending_jobs.empty? && @order.reload.pending?
  end

  always "결제하지 않은 주문은 발송되지 않는다" do
    !@order.reload.shipped?
  end
end
