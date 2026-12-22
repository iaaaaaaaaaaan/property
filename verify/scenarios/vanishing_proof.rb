# 탐색하는 프로세스에 쌓인 것 때문에만 나타나는 일. 행동 bump 는 이 프로세스에서 세 번째로 실행될 때에만
# 잔액을 음수로 만든다. 탐색 중에는 세 번째 실행이 오지만, 그 경로(두 걸음)만 새 프로세스에서
# 처음부터 다시 밟으면 오지 않는다. 실제 앱에서 재현되지 않는 것은 반례가 아니다.
$proven_scenario_runs = 0

class VanishingProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :bump, by: 1..2 do |by:|
    next if @account.balance + by > 3

    $proven_scenario_runs += 1
    @account.update!(balance: $proven_scenario_runs == 3 ? -1 : @account.balance + by)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
