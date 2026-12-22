# 무작위 값에 따라 결과가 달라지는 행동. 세계가 아주 작아서 우연히 닫힐 수 있다.
class RandomProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :roll, account: Account do |account:|
    account.update!(balance: rand(3))
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
