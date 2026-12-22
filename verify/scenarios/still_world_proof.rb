# 아무것도 바꾸지 않는 행동뿐인 세계.
class StillWorldProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  action :look, account: Account do |account:|
    account.reload
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
