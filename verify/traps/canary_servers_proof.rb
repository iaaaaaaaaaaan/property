# 잔액은 음수가 되지 않는다. 요청은 서버 300대 가운데 아무 데나 간다(Server.all.sample). 그 가운데 한 대가 잔액 검사를
# 빼먹은 새 코드를 돌린다. 무작위로 뽑는 문이 Array#sample이 아니라 Active Record 관계의 sample이다.
class CanaryServersProof < Proven::Proof
  setup do
    Server.insert_all!(Array.new(300) { |number| { name: "web-#{number}", canary: number == 299 } })
    Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :withdraw, account: Account do |account:|
    Withdraw.call(account: account, amount: 2)
  rescue Withdraw::Rejected
    # 거절해도 된다
  end

  always "서버를 무작위로 골라도, 잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
