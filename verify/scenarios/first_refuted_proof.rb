class AFirstProof < Proven::Proof
  setup { User.create!(name: "alice") }
  always("사용자가 없다") { User.none? }
end
class BSecondProof < Proven::Proof
  setup { User.create!(name: "alice") }
  action(:go) { exit }
  always("사용자가 있다") { User.exists? }
end
