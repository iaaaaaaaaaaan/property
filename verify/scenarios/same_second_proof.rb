# "지금은 실행을 시작한 그 초다." 시간을 보내는 걸음이 없는 세계에서 탐색의 시계는 걸음마다 몇 마이크로초만 흐르므로,
# 탐색만 보면 참이다. 실제 앱에서는 걸음과 걸음 사이에도 시간이 흐른다.
class SameSecondProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1).pay!
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue Order::InvalidTransition
    # 이미 보낸 주문
  end

  always "시계는 같은 초 안에 있다" do
    Time.current.to_i == Order.first.created_at.to_i
  end
end
