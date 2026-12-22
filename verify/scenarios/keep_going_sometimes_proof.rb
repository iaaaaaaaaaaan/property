class KeepGoingSometimesProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action :drain do
    assert_equal "5", @a.balance.to_i     # wrong assertion in the proof
    @a.update!(balance: 0)
  end
  sometimes("잔액이 0이 된다") { Account.exists?(balance: 0) }
end
