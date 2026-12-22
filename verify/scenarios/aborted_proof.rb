# The app conserves money. Only the proof's own (wrong) assertion, placed between
# the two halves, fails.
class AbortedProof < Proven::Proof
  setup do
    @a = Account.create!(user: User.create!(name: "alice"), balance: 5)
    @b = Account.create!(user: User.create!(name: "bob"), balance: 2)
  end

  action :move_one do
    next if @a.balance.zero?
    @a.update!(balance: @a.balance - 1)
    assert_equal 5, @a.balance
    @b.update!(balance: @b.balance + 1)
  end

  always("돈은 보존된다") { Account.sum(:balance) == 7 }
end
