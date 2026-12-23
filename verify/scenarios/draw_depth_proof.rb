# 걸음마다 수를 뽑고, 끝없이 커지는 세계. 한도에 닿아 멈춘 탐색이 "N걸음 이하의 모든 실행"을 봤다고 말하면 거짓이다:
# 수를 뽑는 걸음은 그때 뽑힌 수 하나로 실행해 봤을 뿐이다.
class DrawDepthProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :roll, account: Account do |account:|
    account.update!(balance: account.balance + rand(1..2))
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
