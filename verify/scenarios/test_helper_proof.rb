require Rails.root.join("test/test_helper").to_s
class TestHelperProof < Proven::Proof
  setup { User.create!(name: "alice") }
  always("사용자가 있다") { User.exists? }
end
