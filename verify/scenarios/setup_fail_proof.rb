class SetupFailProof < Proven::Proof
  setup { User.create!(name: "alice"); User.create!(name: "alice") }
  always("사용자가 있다") { User.exists? }
end
