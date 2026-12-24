# uuid_proof.rb와 같되 행동이 둘이다: 한 상태에서 나가는 걸음이 둘 이상이고, 둘 다 행을 만든다. travel은 없고 앱은 시각을 보지 않는다.
class MinUuidTwoActionsProof < Proven::Proof
  opaque_tokens
  action(:sign_up_a) { Identity.create!(email_address: "a#{Identity.count}@example.com") }
  action(:sign_up_b) { Identity.create!(email_address: "b#{Identity.count}@example.com") }
  bound("두 명까지") { Identity.count <= 2 }
  always("이메일은 겹치지 않는다") { Identity.count == Identity.distinct.count(:email_address) }
end
