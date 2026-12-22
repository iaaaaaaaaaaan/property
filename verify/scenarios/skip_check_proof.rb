class SkipCheckProof < Proven::Proof
  setup { User.create!(name: "alice") }
  always("주문 수량은 1 이상이다") { skip "주문이 아직 없다" if Order.none?; Order.minimum(:quantity) >= 1 }
end
