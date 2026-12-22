require "securerandom"

class RandomSetupProof < Proven::Proof
  setup do
    User.create!(name: "user-#{SecureRandom.hex(4)}")
  end

  always "사용자가 있다" do
    User.exists?
  end
end
