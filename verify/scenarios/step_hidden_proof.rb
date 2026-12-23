# 걸음 전후에 읽는 값이 데이터베이스 밖(전역 변수)에 있다. 탐색에서는 걸음마다 참이었지만 다시 실행하니 답이 달랐다.
# 그러면 증명됐다고 하지 않고 실제 실행을 해 본다: 한 프로세스에서 세 번째 poke가 성질을 깬다.
$proven_scenario_pokes = 0

class StepHiddenProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :poke do
    $proven_scenario_pokes += 1
  end

  every_step "poke는 두 번까지만 일어난다", watch: -> { $proven_scenario_pokes } do |_was, now|
    now <= 2
  end
end
