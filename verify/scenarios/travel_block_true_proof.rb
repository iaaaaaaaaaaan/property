class TravelBlockTrueProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  always("1년 뒤에도 계좌는 있다") { travel_to(1.year.from_now) { Account.exists? } }
end
