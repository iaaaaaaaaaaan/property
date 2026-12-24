# uuid_proof.rb와 같되, 가입마다 그 앞에 travel로 1초를 보낸다. 앱은 id의 순서도 시각도 보지 않는다.
class MinUuidTravelProof < Proven::Proof
  opaque_tokens
  action(:sign_up) do
    travel 1.second
    Identity.create!(email_address: "a#{Identity.count}@example.com")
  end
  bound("두 명까지") { Identity.count <= 2 }
  always("이메일은 겹치지 않는다") { Identity.count == Identity.distinct.count(:email_address) }
end
