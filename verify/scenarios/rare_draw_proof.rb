# 천 번에 한 번 다른 쪽을 타는 행동을 증명 파일이 직접 적었다. 다시 실행해서는 거의 드러나지 않는다: 뽑는 문에서 들어야 한다.
# (이 파일은 앱 폴더 밖에 있다. 증명 파일은 어디에 있든 앱의 코드로 친다.)
class RareDrawProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :settle, account: Account do |account:|
    account.update!(balance: rand(1000) < 1 ? -1 : 1)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
