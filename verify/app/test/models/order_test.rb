require "test_helper"

class OrderTest < ActiveSupport::TestCase
  test "placing an order takes stock" do
    order = Order.place!(user: users(:alice), product: products(:mug), quantity: 2)

    assert order.pending?
    assert_equal 1, products(:mug).reload.stock
  end

  test "cannot order more than the stock" do
    assert_raises(Order::OutOfStock) { Order.place!(user: users(:alice), product: products(:mug), quantity: 4) }
    assert_equal 3, products(:mug).reload.stock
  end

  test "cancelling returns the stock once" do
    order = Order.place!(user: users(:alice), product: products(:mug), quantity: 2)
    order.cancel!

    assert_equal 3, products(:mug).reload.stock
    assert_raises(Order::InvalidTransition) { order.cancel! }
    assert_equal 3, products(:mug).reload.stock
  end

  test "a shipped order cannot be cancelled" do
    order = Order.place!(user: users(:alice), product: products(:mug), quantity: 1)
    order.pay!
    order.ship!

    assert_raises(Order::InvalidTransition) { order.cancel! }
    assert order.reload.shipped?
  end
end
