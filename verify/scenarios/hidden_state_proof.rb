# 결과가 데이터베이스 밖의 상태(전역 변수)에 달려 있다. 상태 공간은 닫히지만,
# "같은 상태에서 같은 행동은 같은 결과"라는 전제가 깨져 있으므로 증명이라고 할 수 없다.
$proven_scenario_calls = 0

class HiddenStateProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :flip, account: Account do |account:|
    $proven_scenario_calls += 1
    account.update!(balance: $proven_scenario_calls.odd? ? 1 : 2)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
