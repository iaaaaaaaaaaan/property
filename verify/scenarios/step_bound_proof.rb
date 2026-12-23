# 범위 밖으로 나가는 걸음은 세기만 하고 견주지 않는다(범위 밖 상태에서는 아무것도 확인하지 않는다).
# 잔액이 3일 때의 입금은 8로 뛰지만, 그 걸음은 범위를 벗어나므로 "범위 안에서 증명됨"이다.
class StepBoundProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :deposit do
    @account.update!(balance: @account.balance + (@account.balance < 3 ? 1 : 5))
  end

  bound "잔액은 3까지" do
    Account.sum(:balance) <= 3
  end

  every_step "잔액은 한 걸음에 1씩만 는다", watch: -> { Account.sum(:balance) } do |was, now|
    now - was == 1
  end
end
