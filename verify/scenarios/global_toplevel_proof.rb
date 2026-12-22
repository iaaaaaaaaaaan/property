# global_setup_proof.rb 와 같은 세계. 프로세스에 남는 설정을 setup 이 아니라 파일의 맨 위에서 정했다.
# 그 설정은 이 파일의 증명을 실행하는 모든 프로세스에 똑같이 있다.
$proven_scenario_limit = 2

class GlobalToplevelProof < Proven::Proof
  setup do
    @a = Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :deposit do
    @a.update!(balance: @a.balance + 1) if @a.balance < $proven_scenario_limit.to_i
  end

  always "잔액은 2 이하다" do
    @a.balance <= 2
  end

  sometimes "잔액이 2가 된다" do
    @a.balance == 2
  end
end
