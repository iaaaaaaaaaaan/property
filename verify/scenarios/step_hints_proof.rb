# "행마다 줄지 않는다"를 처음 적어 볼 때 흔히 쓰는 세 가지 모양(올바른 앱).
class StepHintsProof < Proven::Proof
  setup do
    @buyer = User.create!(name: "buyer")
    mug = Product.create!(name: "Mug", stock: 2, price: 1200)
    Order.place!(user: @buyer, product: mug, quantity: 1)
    Account.create!(user: @buyer, balance: 1)
  end

  action :pay, order: Order do |order:|
    order.pay!
  rescue Order::InvalidTransition
    # 이미 결제한 주문
  end

  action :ship, order: Order do |order:|
    order.ship!
  rescue Order::InvalidTransition
    # 아직 결제하지 않았거나 이미 보낸 주문
  end

  action :deposit, account: Account do |account:|
    account.update!(balance: account.balance + 1) if account.balance < 2
  end

  # README가 권하는 모양(pluck(:id, :열).to_h)을, 비어 있을 수 있는 열에 썼다.
  never_decreases "어느 주문의 배송 시각도 뒤로 가지 않는다" do
    Order.pluck(:id, :shipped_at).to_h
  end

  # 세는 데 흔히 쓰는 Hash.new(0).
  never_decreases "배송된 주문 수는 사람마다 줄지 않는다" do
    Order.shipped.each_with_object(Hash.new(0)) { |order, counts| counts[order.user_id] += 1 }
  end

  # 비어 있는 값 대신 0을 넣었다: 수이던 값이 시각이 된다.
  never_decreases "배송 시각은 뒤로 가지 않는다(없으면 0)" do
    Order.pluck(:id, :shipped_at).to_h { |id, shipped_at| [id, shipped_at || 0] }
  end
end
