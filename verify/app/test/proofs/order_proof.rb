# 주문과 재고: 재고는 사라지거나 불어나지 않고, 주문은 정해진 순서로만 상태가 바뀐다.
# 결제하면 포인트 적립 작업(AwardPointsJob)이 큐에 들어간다. 그 작업은 결제 직후에 실행될 수도,
# 주문이 배송되거나 취소된 뒤에야 실행될 수도 있다. Proven은 그 모든 순서를 살펴본다.
class OrderProof < Proven::Proof
  # 주문 상태가 갈 수 있는 길.
  NEXT = { "pending" => %w[paid cancelled], "paid" => %w[shipped cancelled], "shipped" => [], "cancelled" => [] }.freeze

  setup do
    @buyer = User.create!(name: "buyer")
    Product.create!(name: "Mug", stock: 2, price: 1200)
  end

  action :place, product: Product, quantity: 0..3 do |product:, quantity:|
    Order.place!(user: @buyer, product: product, quantity: quantity)
  rescue Order::OutOfStock, ActiveRecord::RecordInvalid
    # 재고가 모자라거나 수량이 잘못된 주문은 거절되는 것이 정상입니다.
  end

  action :pay, order: Order do |order:|
    order.pay!
  rescue Order::InvalidTransition
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue Order::InvalidTransition
  end

  action :cancel, order: Order do |order:|
    order.cancel!
  rescue Order::InvalidTransition
  end

  # 취소하면 재고가 돌아와 다시 주문할 수 있으므로 주문은 끝없이 늘 수 있습니다.
  # (3건까지로 넓혀도 증명되지만 10분 넘게 걸립니다: 어느 주문이 먼저 바뀌었는지가 시각에 남아, 그 순서마다 다른 상태입니다.)
  bound "주문은 2건까지" do
    Order.count <= 2
  end

  always "재고는 음수가 되지 않는다" do
    Product.where("stock < 0").none?
  end

  always "재고와 취소되지 않은 주문 수량을 합치면 언제나 처음 재고(2)다" do
    Product.all.all? { |product| product.stock + product.orders.where.not(status: :cancelled).sum(:quantity) == 2 }
  end

  always "배송된 주문은 취소되지 않는다" do
    Order.cancelled.where.not(shipped_at: nil).none?
  end

  always "주문 수량은 언제나 1 이상이다" do
    Order.where("quantity < 1").none?
  end

  always "포인트는 적립이 기록된 주문의 수량을 합친 것과 같다" do
    User.all.all? { |user| user.points == user.orders.where.not(points_awarded_at: nil).sum(:quantity) }
  end

  always "취소된 주문에는 적립 기록이 없다" do
    Order.cancelled.where.not(points_awarded_at: nil).none?
  end

  # 걸음마다: 걸음 전의 주문 상태와 걸음 뒤의 주문 상태를 견준다.
  every_step "주문 상태는 정해진 길로만 바뀐다", watch: -> { Order.pluck(:id, :status).to_h } do |was, now|
    was.all? { |id, status| now[id] == status || NEXT.fetch(status).include?(now[id]) }
  end

  sometimes "포인트가 적립된다" do
    User.where("points > 0").exists?
  end

  sometimes "주문이 배송까지 간다" do
    Order.shipped.exists?
  end

  sometimes "취소한 뒤 재고가 모두 돌아온다" do
    Order.cancelled.exists? && Product.sum(:stock) == 2
  end
end
