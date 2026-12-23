# 증명 파일이 읽히면서 무작위로 수를 뽑아 상수에 담는다: 무엇을 확인하는 증명인지가 실행할 때마다 다르다.
class RandomDomainProof < Proven::Proof
  LIMIT = rand(2..3)

  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :deposit, account: Account do |account:|
    account.update!(balance: account.balance + 1) if account.balance < LIMIT
  end

  always "잔액은 3을 넘지 않는다" do
    Account.where("balance > 3").none?
  end
end
