class BrokenCheckProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.first.no_such_method >= 0
  end
end
