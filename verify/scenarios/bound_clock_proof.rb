class BoundClockProof < Proven::Proof
  clock Time.utc(2027, 1, 1)
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: 1..2) { |balance:| @a.update!(balance: balance) }
  bound("1월 2일에도 계좌는 1개") { travel_to Time.utc(2027, 1, 2); Account.count == 1 }
  always("오늘은 1월 1일이 아니다") { Time.current.day != 1 }
end
