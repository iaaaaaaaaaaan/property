# 탐색하는 프로세스에 쌓인 것 때문에만 나타나고, 실제 실행에서는 일어날 수 없는 일. 행동 bump 는 이 프로세스에서
# 다섯 번째로 실행될 때에만 잔액을 음수로 만든다. 탐색하는 프로세스는 상태를 되돌려 가며 bump 를 다섯 번 넘게
# 실행하지만, 실제 실행 하나에서는 잔액이 3을 넘지 못하므로 bump 가 많아야 세 번 실행된다.
# 재현되지 않고, 실제 실행을 따로 해 봐도 나오지 않는 것은 반례가 아니다.
$proven_scenario_bumps = 0

class VanishingForGoodProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :bump, by: 1..2 do |by:|
    next if @account.balance + by > 3

    $proven_scenario_bumps += 1
    @account.update!(balance: $proven_scenario_bumps == 5 ? -1 : @account.balance + by)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
