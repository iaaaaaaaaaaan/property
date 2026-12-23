# 걸음 전후를 견주는 성질 네 가지를 올바른 앱에서: 주문 상태가 가는 길, 줄지 않는 수, 늘지 않는 수.
class StepOrderProof < Proven::Proof
  NEXT = { "pending" => %w[paid cancelled], "paid" => %w[shipped cancelled], "shipped" => [], "cancelled" => [] }.freeze

  setup do
    @buyer = User.create!(name: "buyer")
    Product.create!(name: "Mug", stock: 2, price: 1200)
  end

  action :place, product: Product, quantity: 1..2 do |product:, quantity:|
    Order.place!(user: @buyer, product: product, quantity: quantity)
  rescue Order::OutOfStock, ActiveRecord::RecordInvalid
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

  bound "주문은 1건까지" do
    Order.count <= 1
  end

  every_step "주문 상태는 정해진 길로만 바뀐다", watch: -> { Order.pluck(:id, :status).to_h } do |was, now|
    was.all? { |id, status| now[id] == status || NEXT.fetch(status).include?(now[id]) }
  end

  never_decreases "배송된 주문의 수는 줄지 않는다" do
    Order.shipped.count
  end

  never_increases "재고와 주문 수량의 합은 늘지 않는다" do
    Product.sum(:stock) + Order.where.not(status: :cancelled).sum(:quantity)
  end

  never_decreases "주문 수는 줄지 않는다" do
    Order.count
  end
end
