# A coupon. Soft-deleted coupons are hidden by default; expired ones are swept.
class Coupon < ApplicationRecord
  class NotRedeemable < StandardError; end

  default_scope { where(deleted_at: nil) }

  scope :expired, -> { where("expires_at < CURRENT_TIMESTAMP") }

  validates :code, presence: true, uniqueness: true
  validates :uses, :max_uses, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Uses the coupon once. A deleted, expired or used-up coupon cannot be redeemed.
  def self.redeem!(code)
    transaction do
      coupon = lock.find_by(code: code)
      raise NotRedeemable, "no such coupon" unless coupon
      raise NotRedeemable, "expired" if coupon.expires_at <= Time.current
      raise NotRedeemable, "used up" if coupon.uses >= coupon.max_uses

      coupon.update!(uses: coupon.uses + 1)
      coupon
    end
  end

  def self.sweep_expired!
    unscoped.expired.delete_all
  end

  def soft_delete!
    update!(deleted_at: Time.current)
  end

  def restore!
    update!(deleted_at: nil)
  end
end
