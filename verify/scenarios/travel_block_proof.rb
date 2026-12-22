class TravelBlockProof < Proven::Proof
  clock Time.utc(2027, 1, 1)
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }

  action :next_day, balance: 1..2 do |balance:|
    @a.update!(balance: balance)
    assert_equal balance, @a.reload.balance
    travel_to(Time.utc(2027, 1, 2)) do
      @a.update!(balance: -1)
      flunk "이 단언은 언제나 실패한다"
    end
  end

  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
