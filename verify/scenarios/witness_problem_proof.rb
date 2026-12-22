# The refund code never gets past the typo; in the app the balance is 5 again afterwards.
class WitnessProblemProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action :charge_and_refund do
    @a.update!(balance: 0)
    @a.blance                      # typo in the proof
    @a.update!(balance: 5)
  end
  sometimes("잔액이 0으로 남는다") { Account.exists?(balance: 0) }
end
