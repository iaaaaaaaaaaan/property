# 행동이 바꾼 인스턴스 변수는 다음 블록으로 이어진다. 앱에는 없고 증명이 따로 세는 값도 상태의 일부다.
class IvarCarryProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 0)
    @deposits = 0
    @log = []
  end

  action :deposit do
    @account.update!(balance: @account.balance + 1)
    @deposits += 1
    @log << @account.balance
  end

  bound "입금은 세 번까지" do
    @deposits <= 3
  end

  always "잔액은 입금한 횟수와 같다" do
    @account.balance == @deposits && @log == (1..@deposits).to_a
  end

  sometimes "세 번 입금한다" do
    @deposits == 3
  end
end
