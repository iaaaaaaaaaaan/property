# setup 이 프로세스에 남는 설정(전역 변수, ENV, 클래스 변수)을 바꾼다. 그 설정은 DB에도, 인스턴스 변수에도 없다.
# 새 프로세스에서 다시 실행하면 결과가 달라지므로 증명됐다고 하지 않는다.
class GlobalSetupProof < Proven::Proof
  setup do
    $proven_scenario_limit = 2
    @a = Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :deposit do
    @a.update!(balance: @a.balance + 1) if @a.balance < $proven_scenario_limit.to_i
  end

  always "잔액은 2 이하다" do
    @a.balance <= 2
  end
end
