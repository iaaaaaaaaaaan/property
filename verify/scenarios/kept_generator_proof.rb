# 씨앗을 주어 만든 생성기라도, 한 걸음에서 만들어 두고 다른 걸음에서 뽑으면 "몇 번째 수인가"가 숨은 상태다.
# 이 씨앗(2024)으로는 401번째에 뽑힌 수가 천에 하나인 쪽이다: 그때 잔액이 음수가 된다. 다시 실행해 보는 것으로는 거기까지 가지 못한다.
class KeptGeneratorProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :roll, account: Account do |account:|
    account.update!(balance: self.class.dice.rand(1000) < 1 ? -1 : 1)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end

  def self.dice = @dice ||= Random.new(2024)
end
