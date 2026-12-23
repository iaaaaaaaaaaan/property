# every_step의 모양(|was, now|)으로 적은 never_decreases: 블록은 값을 돌려줘야 하는데 견주려고 한다. 받지 않는다.
class StepArityRefusedProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :deposit do
    @account.update!(balance: @account.balance + 1) if @account.balance < 3
  end

  never_decreases "잔액은 줄지 않는다" do |was, now|
    now >= was
  end
end
