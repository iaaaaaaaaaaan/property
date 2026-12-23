# 함께 읽은 파일에 따라 선언이 달라지는 증명. a_proof.rb 와 함께 읽으면 "모든 상품은 유효하다"가 선언되고,
# 혼자 읽으면 선언되지 않는다. (이 세계에서 그 성질은 거짓이다: discount 가 가격을 음수로 만든다.)
class ShiftingSecondProof < Proven::Proof
  setup { Product.create!(name: "Mug", stock: 1, price: 1) }
  action(:discount) { Product.update_all("price = -1") }
  always("상품은 하나다") { Product.count == 1 }
  if defined?(ShiftingFirstProof)
    always("모든 상품은 유효하다") { Product.all.all?(&:valid?) }
  end
end
