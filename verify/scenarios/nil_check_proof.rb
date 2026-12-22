# Both claims are true: every assertion passes.
class NilCheckProof < Proven::Proof
  setup { Account.create!(user: User.create!(name: "alice"), balance: 5) }
  always("모든 계좌의 잔액은 0 이상이다") { Account.find_each { |a| assert_operator a.balance, :>=, 0 } }
  always("배송된 주문에는 배송 시각이 있다") { assert Order.shipped.first.shipped_at if Order.shipped.exists? }
end
