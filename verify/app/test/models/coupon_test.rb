require "test_helper"

class CouponTest < ActiveSupport::TestCase
  setup do
    @coupon = Coupon.create!(code: "WELCOME", max_uses: 2, expires_at: 2.days.from_now)
  end

  test "can be redeemed up to its limit" do
    2.times { Coupon.redeem!("WELCOME") }

    assert_equal 2, @coupon.reload.uses
    assert_raises(Coupon::NotRedeemable) { Coupon.redeem!("WELCOME") }
  end

  test "a deleted coupon is hidden and cannot be redeemed until it is restored" do
    @coupon.soft_delete!

    assert_nil Coupon.find_by(code: "WELCOME")
    assert_raises(Coupon::NotRedeemable) { Coupon.redeem!("WELCOME") }

    @coupon.restore!
    assert_equal 1, Coupon.redeem!("WELCOME").uses
  end

  test "an expired coupon cannot be redeemed" do
    travel 3.days do
      assert_raises(Coupon::NotRedeemable) { Coupon.redeem!("WELCOME") }
    end
  end
end
