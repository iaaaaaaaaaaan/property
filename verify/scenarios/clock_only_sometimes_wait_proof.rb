# clock_only_sometimes_proof.rb 를 보고서가 알려 준 대로 고친 증명: 1초를 보내는 걸음을 적고 범위를 정했다.
# 이제 "걸음 사이에 시간이 흐르는 경우"가 세계 안에 있으므로, 탐색이 그 경우를 직접 보고 판정한다.
class ClockOnlySometimesWaitProof < Proven::Proof
  clock Time.utc(2030, 1, 1)

  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }

  action(:deposit) { @a.update!(balance: 1) }

  action(:wait) { travel 1.second }

  bound("2초까지만") { Time.current < Time.utc(2030, 1, 1, 0, 0, 3) }

  always("계좌는 하나다") { Account.count == 1 }

  sometimes("만든 지 0.5초가 넘은 때가 있다") { Time.current - Account.first.created_at > 0.5 }
end
