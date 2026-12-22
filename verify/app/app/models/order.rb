# pending -> paid -> shipped, and pending/paid -> cancelled (which returns the stock).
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

  def pay!
    with_lock do
      raise InvalidTransition, "cannot pay a #{status} order" unless pending?

      update!(status: :paid)
    end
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
      update!(status: :cancelled)
    end
  end
end
