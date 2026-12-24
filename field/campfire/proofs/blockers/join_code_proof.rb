# 막는 것 4: setup에서 무작위로 뽑는 값. Account는 만들 때 가입 코드를 SecureRandom으로 뽑는다. 다음 줄에서 정해진 값으로 덮어쓰면(create_account) 괜찮다.
class JoinCodeProof < Proven::Proof
  setup { Account.create!(name: "Campfire") }
  action(:rename) { Account.first.update!(name: "Renamed") }
  always("계정은 하나다") { Account.count == 1 }
end
