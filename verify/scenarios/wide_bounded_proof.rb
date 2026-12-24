# 범위가 있지만 넓은 세계: 상품 세 개의 재고를 저마다 0에서 6까지 올린다. 어느 상품을 언제 올렸는지(updated_at의 순서)도 상태라서,
# 범위 안의 상태가 수백 개를 넘는다.
class WideBoundedProof < Proven::Proof
  setup do
    %w[A B C].each { |name| Product.create!(name: name, stock: 0, price: 1) }
  end

  action :restock, product: Product do |product:|
    product.update!(stock: product.stock + 1)
  end

  bound("재고는 6개까지") { Product.where("stock > 6").none? }

  always("재고는 음수가 되지 않는다") { Product.where("stock < 0").none? }
end
