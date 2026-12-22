class ReservedIvarProof < Proven::Proof
  setup do
    @request = Order.create!(user: User.create!(name: "a"), product: Product.create!(name: "Mug", stock: 1, price: 1), quantity: 1)
  end
  always("주문은 pending이 아니다") { @request&.status != "pending" }   # FALSE: it is pending
end
