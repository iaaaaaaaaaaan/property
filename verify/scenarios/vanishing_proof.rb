# 프로세스에서 딱 한 번만 일어나는 일. 탐색 중에는 보이지만 처음부터 다시 하면 일어나지 않는다.
$proven_scenario_fired = false

class VanishingProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :once, account: Account do |account:|
    next if $proven_scenario_fired

    $proven_scenario_fired = true
    account.update_columns(balance: -1)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
