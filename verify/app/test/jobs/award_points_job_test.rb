require "test_helper"

class AwardPointsJobTest < ActiveJob::TestCase
  test "paying an order earns one point per item, once the job has run" do
    order = Order.place!(user: users(:alice), product: products(:mug), quantity: 2)

    assert_enqueued_with(job: AwardPointsJob, args: [order]) { order.pay! }
    assert_equal 0, users(:alice).reload.points

    perform_enqueued_jobs
    assert_equal 2, users(:alice).reload.points
    assert order.reload.points_awarded_at
  end

  test "the job awards points only once" do
    order = Order.place!(user: users(:alice), product: products(:mug), quantity: 1)
    order.pay!
    perform_enqueued_jobs
    AwardPointsJob.perform_now(order)

    assert_equal 1, users(:alice).reload.points
  end

  test "cancelling a paid order takes the points back" do
    order = Order.place!(user: users(:alice), product: products(:mug), quantity: 2)
    order.pay!
    perform_enqueued_jobs
    order.cancel!

    assert_equal 0, users(:alice).reload.points
    assert_nil order.reload.points_awarded_at
  end
end
