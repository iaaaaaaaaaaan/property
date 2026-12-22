class LineItem < ApplicationRecord
  belongs_to :order
  belongs_to :product

  # 심어 둔 버그 2: 상한이 없어서 큰 수량은 검증을 통과한 뒤 저장에서 터진다.
  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
end
