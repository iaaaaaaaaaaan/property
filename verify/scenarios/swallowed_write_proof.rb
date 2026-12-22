# order_proof world; the claim is FALSE: 1 Mug can be ordered from the start.
class SwallowedWriteProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    @mug = Product.create!(name: "Mug", stock: 2, price: 1200)
  end

  action :restock, to: 0..2 do |to:|
    @mug.update!(stock: to)
  end

  always "머그는 절대로 주문할 수 없다" do
    Order.place!(user: @buyer, product: @mug, quantity: 1)
    false
  rescue StandardError
    true
  end

  sometimes "머그를 주문할 수 있다" do
    Order.place!(user: @buyer, product: @mug, quantity: 1)
    true
  rescue ActiveRecord::ActiveRecordError, Order::OutOfStock
    false
  end
end
