class TruthyProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: -1..1) { |balance:| @a.update!(balance: balance) }
  always("음수 잔액 계좌는 0개다") { Account.where("balance < 0").count }
  sometimes("주문이 배송된다") { Order.shipped }
  sometimes("환불된 주문이 있다") { Order.where(status: "refunded").to_a }
end
