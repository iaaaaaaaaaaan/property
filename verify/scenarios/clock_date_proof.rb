class ClockDateProof < Proven::Proof
  clock Date.new(2027, 1, 1)
  setup { User.create!(name: "alice") }
  always("사용자가 있다") { User.exists? }
end
