class NoPropertyProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:set, balance: 1..2) { |balance:| @a.update!(balance: balance) }
end
