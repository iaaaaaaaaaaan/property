# uuid_travel_proof.rb에서 시간을 보내는 일을 따로 떼어, 아무 때나 밟을 수 있는 걸음으로 두었다(Proven의 메시지가 말하는 '시간만 보내는 걸음').
class MinUuidTravelApartProof < Proven::Proof
  opaque_tokens
  setup { @waits = 0 }
  action(:wait) { travel 1.second; @waits += 1 }
  action(:sign_up) { Identity.create!(email_address: "a#{Identity.count}@example.com") }
  bound("두 명까지, 기다리기는 두 번까지") { Identity.count <= 2 && @waits <= 2 }
  always("이메일은 겹치지 않는다") { Identity.count == Identity.distinct.count(:email_address) }
end
