# 걸음 안에서 씨앗을 주어 만든 생성기는 만들 때마다 같은 수를 낸다. 무작위가 아니다: 판정한다.
class SeededGeneratorProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :roll, account: Account, seed: [1, 2, 3] do |account:, seed:|
    dice = Random.new(seed)
    account.update!(balance: dice.rand(3) + [1, 2, 3].sample(random: dice) + dice.random_number(2) + [0, 1].shuffle(random: dice).first)
  end

  always "잔액은 1에서 7 사이다" do
    Account.where("balance < 1 OR balance > 7").none?
  end
end
