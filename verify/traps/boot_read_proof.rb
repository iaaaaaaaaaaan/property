# 관리자만 배송 처리를 할 수 있다. 관리자에서 물러난 사람은 더는 할 수 없어야 한다.
class BootReadProof < Proven::Proof
  setup do
    @boss = User.create!(name: "boss", admin: true)
    @order = Order.place!(user: @boss, product: Product.create!(name: "Mug", stock: 1, price: 1200), quantity: 1)
    @order.pay!
  end

  action :step_down do
    @boss.update!(admin: false)
  end

  action :ship do
    post session_path, params: { name: "boss" }
    post ship_order_path(@order)
    assert_response :forbidden unless @boss.reload.admin?
  end

  always "주문은 하나다" do
    Order.count == 1
  end
end
