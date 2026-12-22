# The second claim is FALSE in the start state.
class TravelCheckProof < Proven::Proof
  clock Time.utc(2027, 1, 1)
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }

  action :set, balance: 1..2 do |balance:|
    @a.update!(balance: balance)
  end

  always "한 달 뒤에도 계좌는 있다" do
    travel 31.days
    Account.exists?
  end

  always "지금은 2월이다" do
    Time.current.month == 2
  end

  sometimes "지금은 1월이다" do
    Time.current.month == 1
  end
end
