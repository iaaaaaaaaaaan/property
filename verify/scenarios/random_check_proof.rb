$looks = 0
class RandomCheckProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: 1..3) { |balance:| @a.update!(balance: balance) }
  always("늘 참은 아닌 것") { ($looks += 1) <= 4 }   # true the first 4 times, false ever after
end
