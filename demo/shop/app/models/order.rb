class Order < ApplicationRecord
  belongs_to :user
  belongs_to :coupon, optional: true
  has_many :line_items, dependent: :destroy
  has_many :payments

  enum :status, { cart: "cart", paid: "paid" }

  validates :paid_at, presence: true, if: :paid?

  def subtotal_cents
    line_items.sum { |item| item.product.price_cents * item.quantity }
  end

  # 심어 둔 버그 1: 쿠폰이 소계보다 크면 합계가 음수가 된다.
  def recalculate!
    update!(total_cents: subtotal_cents - (coupon&.amount_cents || 0))
  end
end
