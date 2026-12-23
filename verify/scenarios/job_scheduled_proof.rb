class ProvenScenarioReminderJob < ActiveJob::Base
  def perform(order)
    order.update!(shipped_at: Time.current)
  end
end

# 한 시간 뒤로 예약한 작업. Proven은 그 작업을 실행하기 전에 시계를 예약 시각으로 옮긴다.
class JobScheduledProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    mug = Product.create!(name: "Mug", stock: 1, price: 1)
    @order = Order.create!(user: buyer, product: mug, quantity: 1)
  end

  action :remind_later do
    ProvenScenarioReminderJob.set(wait: 1.hour).perform_later(@order) if pending_jobs.empty? && @order.shipped_at.nil?
  end

  always "예약한 작업은 예약 시각보다 먼저 실행되지 않는다" do
    Order.where.not(shipped_at: nil).all? { |order| order.shipped_at >= order.created_at + 1.hour }
  end

  sometimes "예약한 작업이 실행된다" do
    Order.where.not(shipped_at: nil).exists?
  end
end
