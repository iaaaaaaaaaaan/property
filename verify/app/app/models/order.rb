# pending -> paid -> shipped, and pending/paid -> cancelled (which returns the stock).
# Paying earns loyalty points a little later (AwardPointsJob); cancelling takes them back.
class Order < ApplicationRecord
  class OutOfStock < StandardError; end
  class InvalidTransition < StandardError; end

  belongs_to :user
  belongs_to :product

  enum :status, { pending: "pending", paid: "paid", shipped: "shipped", cancelled: "cancelled" }, default: :pending

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }

  def self.place!(user:, product:, quantity:)
    transaction do
      product.lock!
      order = new(user: user, product: product, quantity: quantity)
      order.validate!
      raise OutOfStock, "only #{product.stock} left" if product.stock < quantity

      product.update!(stock: product.stock - quantity)
      order.save!
      order
    end
  end

  # Ships the paid order that has been waiting longest (first in, first out).
  def self.ship_oldest!
    paid.order(:created_at).first&.ship!
  end

  # Cancels the most recent order that can still be cancelled.
  def self.cancel_latest!
    where(status: %w[pending paid]).order(created_at: :desc).first&.cancel!
  end

  def pay!
    with_lock do
      raise InvalidTransition, "cannot pay a #{status} order" unless pending?

      update!(status: :paid)
    end
    AwardPointsJob.perform_later(self)
  end

  def ship!
    with_lock do
      raise InvalidTransition, "cannot ship a #{status} order" unless paid?

      update!(status: :shipped, shipped_at: Time.current)
    end
  end

  def cancel!
    with_lock do
      raise InvalidTransition, "cannot cancel a #{status} order" unless pending? || paid?

      product.lock!
      product.update!(stock: product.stock + quantity)
      user.decrement!(:points, quantity) if points_awarded_at
      update!(status: :cancelled, points_awarded_at: nil)
    end
  end
end
