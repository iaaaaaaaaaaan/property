# 범위가 시작 상태부터 배제한다. 확인할 상태가 하나도 없는데 "증명됨"이 나오면 안 된다.
class EmptyWorldProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 5)
  end

  bound "계좌가 없다" do
    Account.none?
  end

  always "아무 계좌도 없다" do
    Account.none?
  end
end
