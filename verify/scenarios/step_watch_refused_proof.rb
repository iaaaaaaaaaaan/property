# every_step의 모양(watch:)으로 적은 never_decreases: 블록이 없으니 견줄 것이 없다. 받지 않고, 어떻게 적는지 알려 준다.
class StepWatchRefusedProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :deposit do
    @account.update!(balance: @account.balance + 1) if @account.balance < 3
  end

  never_decreases "잔액은 줄지 않는다", watch: -> { Account.sum(:balance) }
end
