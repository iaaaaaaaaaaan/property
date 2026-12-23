# 시계만 읽는 sometimes 블록: "만든 지 0.5초가 넘은 때가 있다". 시간을 보내는 걸음이 없는 세계에서 탐색은 모든 걸음을
# 같은 초 안에 실행하므로 이 블록은 어디서도 참이 아니다. 실제 앱에서는 걸음 사이에 시간이 흐르므로 곧 참이 된다.
# 탐색이 본 답과 실제가 다르므로 "일어나지 않는다"고도, 다른 성질이 증명됐다고도 하지 않는다.
class ClockOnlySometimesProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }

  action(:deposit) { @a.update!(balance: 1) }

  always("계좌는 하나다") { Account.count == 1 }

  sometimes("만든 지 0.5초가 넘은 때가 있다") { Time.current - Account.first.created_at > 0.5 }
end
