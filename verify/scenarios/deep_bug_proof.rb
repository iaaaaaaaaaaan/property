# 여섯 걸음을 가야 깨지는 성질.
class DeepBugProof < Proven::Proof
  setup do
    Product.create!(name: "Counter", stock: 0, price: 1)
  end

  action :increment, product: Product do |product:|
    product.update!(stock: product.stock + 1) if product.stock < 8
  end

  always "카운터는 6보다 작다" do
    Product.where("stock >= 6").none?
  end
end
