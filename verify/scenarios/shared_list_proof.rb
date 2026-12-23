# 증명이 스스로 적어 두는 장부: 목록 하나를 두 이름으로 가리킨다(@deposits와 @ledger["alice"]).
# 테스트에서는 한쪽에 덧붙이면 다른 쪽에서도 보인다. 예전에는 블록마다 두 변수에 따로따로 복사본이 전해져서,
# 올바른 앱에 반례를 냈다.
class SharedListProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 0)
    @deposits = []                     # 이 증명이 입금한 것
    @ledger = { "alice" => @deposits } # 같은 목록을 주인 이름으로
    @note = +"입금:"                    # 얼리지 않은 문자열도 마찬가지다
    @notes = [@note]
  end

  action :deposit, amount: 1..2 do |amount:|
    next if @deposits.size >= 2

    @account.update!(balance: @account.balance + amount)
    @deposits << amount
    @note << " #{amount}"
  end

  always "잔액은 장부에 적힌 입금의 합이다" do
    @account.reload.balance == @ledger.fetch("alice").sum
  end

  always "두 이름은 같은 것을 가리킨다" do
    @ledger.fetch("alice").equal?(@deposits) && @notes.first.equal?(@note) && @note.count(" ") == @deposits.size
  end
end
