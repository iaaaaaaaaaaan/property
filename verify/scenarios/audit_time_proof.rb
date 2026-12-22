# 세계는 금방 닫히지만(실행 4번), 재확인은 시간 한도 안에 끝나지 않는다(64번 이상 다시 실행해야 한다).
class AuditTimeProof < Proven::Proof
  budget seconds: 3
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }
  action(:set, balance: 0..1) { |balance:| sleep 0.25; @a.update!(balance: balance) }
  always("계좌가 있다") { Account.exists? }
end
