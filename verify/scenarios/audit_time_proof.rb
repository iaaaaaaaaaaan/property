# 세계는 금방 닫히지만(실행 6번), 재확인은 시간 한도 안에 끝나지 않는다: 걸음 하나가 0.2초쯤 걸리고(느린 SQL 문장),
# 재확인은 같은 걸음들을 수십 번 다시 실행해야 한다.
# (sleep으로 느리게 만들지 않는다. Proven에서 sleep은 기다리지 않고 시계만 보내므로, 그 세계는 금방 끝나고 다른 이유로 모름이 된다.)
class AuditTimeProof < Proven::Proof
  budget seconds: 5
  SLOW = "WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < 1000000) SELECT count(*) FROM c"
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }
  action(:set, balance: 0..1) { |balance:| Account.connection.select_value(SLOW); @a.update!(balance: balance) }
  always("계좌가 있다") { Account.exists? }
end
