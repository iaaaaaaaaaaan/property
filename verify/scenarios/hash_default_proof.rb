# 기본값이 있는 Hash 를 인스턴스 변수에 담았다. 다음 블록으로는 키와 값만 전달되므로, 없는 키를 물으면
# true 대신 nil 이 나온다: 아래 행동은 0 말고는 아무 금액도 시도하지 않게 되고, 성질이 공허하게 참이 된다.
class HashDefaultProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 3)
    @tried = Hash.new(true) # 기본: 시도한다
    @tried[0] = false       # ...0 만 빼고
  end

  action :withdraw, amount: 0..5 do |amount:|
    next unless @tried[amount]

    @account.update!(balance: @account.balance - amount) # 검사를 빠뜨린 출금
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
