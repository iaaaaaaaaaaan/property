# uuid_proof.rb와 같되 opaque_tokens를 적지 않았다.
class MinUuidPlainProof < Proven::Proof
  action(:sign_up) { Identity.create!(email_address: "a#{Identity.count}@example.com") }
  bound("두 명까지") { Identity.count <= 2 }
  always("이메일은 겹치지 않는다") { Identity.count == Identity.distinct.count(:email_address) }
end
