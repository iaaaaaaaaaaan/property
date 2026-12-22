# "로드된 모델마다 성질 하나"로 적은 증명. 무엇이 로드됐는지는 함께 읽은 파일에 따라 달라진다:
# 혼자 읽으면 ApplicationRecord.descendants 가 비어 있어 "모든 Product 는 유효하다"가 선언되지 않는다.
# (이 세계에서 그 성질은 거짓이다: discount 가 가격을 음수로 만든다.)
class ShiftingSecondProof < Proven::Proof
  setup { Object.const_get(:Product).create!(name: "Mug", stock: 1, price: 1) }
  action(:discount) { Object.const_get(:Product).update_all("price = -1") }
  always("상품은 하나다") { Object.const_get(:Product).count == 1 }
  ApplicationRecord.descendants.sort_by(&:name).each do |model|
    always("모든 #{model.name}은(는) 유효하다") { model.all.all?(&:valid?) }
  end
end
