# 시계는 멈춰 있다. 시각을 기록하는 행동을 몇 번 실행하든 같은 시각이 남는다.
class FrozenClockProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    product = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: product, quantity: 1).pay!
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue Order::InvalidTransition
  end

  always "기록된 시각은 멈춘 시계의 시각이다" do
    Order.where.not(shipped_at: nil).all? { |order| order.shipped_at == Time.current }
  end

  sometimes "시각이 기록된다" do
    Order.where.not(shipped_at: nil).exists?
  end
end
