# 이 파일이 먼저 읽힌다. 그래서 파일을 모두 함께 읽을 때는 b_proof.rb 가 ShiftingFirstProof 를 본다.
class ShiftingFirstProof < Proven::Proof
  setup { Product.create!(name: "Mug", stock: 1, price: 1) }
  action(:look, product: Product) { |product:| next }
  always("상품이 있다") { Product.exists? }
end
