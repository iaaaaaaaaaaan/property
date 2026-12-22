# With --keep-going: the action never gets past its first line, yet the claim is "proved".
class KeepGoingProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action :overdraw do
    assert_equal "5", @a.balance          # typo in the proof: always fails
    @a.update!(balance: -1)               # the app bug, never reached
  end
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
