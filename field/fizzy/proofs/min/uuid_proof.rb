# 가장 작은 세계: 행 하나를 만든다. fizzy의 모든 기본 키는 UUIDv7(SecureRandom.uuid_v7 → blob 16바이트)이라, 앞 48비트가 운영체제 시계의 밀리초다.
class MinUuidProof < Proven::Proof
  opaque_tokens
  action(:sign_up) { Identity.create!(email_address: "a#{Identity.count}@example.com") }
  bound("두 명까지") { Identity.count <= 2 }
  always("이메일은 겹치지 않는다") { Identity.count == Identity.distinct.count(:email_address) }
end
