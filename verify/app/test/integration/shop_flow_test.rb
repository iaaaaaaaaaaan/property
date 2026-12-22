require "test_helper"

class ShopFlowTest < ActionDispatch::IntegrationTest
  test "transfer over HTTP" do
    post session_path, params: { name: "alice" }
    post transfers_path, params: { source_id: accounts(:alice).id, destination_id: accounts(:bob).id, amount: 40 }

    assert_response :created
    assert_equal 60, accounts(:alice).reload.balance

    post transfers_path, params: { source_id: accounts(:bob).id, destination_id: accounts(:alice).id, amount: 1 }
    assert_response :forbidden

    post transfers_path, params: { source_id: accounts(:alice).id, destination_id: accounts(:bob).id, amount: 61 }
    assert_response :unprocessable_entity
  end

  test "order lifecycle over HTTP" do
    post session_path, params: { name: "alice" }
    post orders_path, params: { product_id: products(:mug).id, quantity: 2 }
    assert_response :created
    order = Order.last

    post pay_order_path(order)
    assert_response :success

    post ship_order_path(order)
    assert_response :forbidden

    post session_path, params: { name: "root" }
    post ship_order_path(order)
    assert_response :success
    assert order.reload.shipped?

    post cancel_order_path(order)
    assert_response :unprocessable_entity
  end
end
