# Gives the buyer one loyalty point per item, some time after the order was paid.
# By the time it runs the order may have moved on, so it looks again.
class AwardPointsJob < ApplicationJob
  def perform(order)
    order.with_lock do
      next unless order.paid? || order.shipped?
      next if order.points_awarded_at

      order.update!(points_awarded_at: Time.current)
      order.user.increment!(:points, order.quantity)
    end
  end
end
