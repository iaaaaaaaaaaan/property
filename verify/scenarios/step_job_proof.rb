# 큐 작업이 실행되는 걸음에는 단언을 적을 자리가 없다. 걸음 전후를 견주는 성질은 그 걸음도 본다.
class StepJobProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    @order = Order.place!(user: @buyer, product: Product.create!(name: "Mug", stock: 1, price: 1200), quantity: 1)
  end

  action :pay do
    @order.pay!
  rescue Order::InvalidTransition
  end

  never_increases "포인트는 늘지 않는다" do
    User.sum(:points)
  end
end
