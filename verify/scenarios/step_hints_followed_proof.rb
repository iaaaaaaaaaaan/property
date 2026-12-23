# step_hints_proof.rb와 step_errors_proof.rb의 안내를 그대로 따른 증명: 올바른 앱이므로 증명되어야 한다.
class StepHintsFollowedProof < Proven::Proof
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

  # "값이 nil인 행은 빼고 돌려주세요"
  never_decreases "어느 주문의 배송 시각도 뒤로 가지 않는다" do
    Order.where.not(shipped_at: nil).pluck(:id, :shipped_at).to_h
  end

  # "행마다 견주려면 id를 키로 한 해시를"
  never_decreases "어느 계좌의 잔액도 줄지 않는다" do
    Account.pluck(:id, :balance).to_h
  end

  # "'있던 것이 빠지지 않는다'를 말하려면 Set을"
  never_decreases "배송된 주문은 배송된 채로 남는다" do
    Order.shipped.ids.to_set
  end
end
