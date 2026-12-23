# 시계는 멈춰 있지 않다: 읽을 때마다 조금씩 흐른다. 그래서 기록된 시각은 언제나 "지금"보다 앞이고,
# 나중에 기록한 시각이 더 나중이다. 그래도 같은 상태는 다시 만나면 알아보므로(시각은 앞뒤 순서로 구별한다) 세계가 닫힌다.
class TickingClockProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    product = Product.create!(name: "Mug", stock: 2, price: 1200)
    2.times { Order.place!(user: buyer, product: product, quantity: 1).pay! }
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue Order::InvalidTransition
  end

  always "기록된 시각은 지금보다 앞이다" do
    Order.where.not(shipped_at: nil).all? { |order| order.shipped_at < Time.current }
  end

  always "같은 시각이 두 번 기록되지 않는다" do
    times = Order.where.not(shipped_at: nil).map(&:shipped_at)
    times.uniq.size == times.size
  end

  always "주문을 고친 시각은 만든 시각보다 뒤다" do
    Order.all.all? { |order| order.updated_at > order.created_at }
  end

  always "시계는 같은 초 안에 있다" do
    Time.current.to_i == Order.first.created_at.to_i
  end

  sometimes "먼저 만든 주문이 나중에 배송된다" do
    first, second = Order.order(:id).map(&:shipped_at)
    !first.nil? && !second.nil? && first > second
  end

  sometimes "먼저 만든 주문이 먼저 배송된다" do
    first, second = Order.order(:id).map(&:shipped_at)
    !first.nil? && !second.nil? && first < second
  end
end
