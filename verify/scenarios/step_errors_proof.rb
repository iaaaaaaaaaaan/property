# 걸음 전후를 견주는 성질이 답을 낼 수 없는 경우들. 저마다 까닭을 알려 주고 "모름"이 된다.
class StepErrorsProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :deposit do
    @account.update!(balance: @account.balance + 1) if @account.balance < 3
  end

  every_step "레코드를 돌려줌", watch: -> { Account.first } do |was, now|
    now.balance >= was.balance
  end

  every_step "질의를 돌려줌", watch: -> { Account.where("balance > 0") } do |was, now|
    now.count >= was.count
  end

  every_step "참도 거짓도 아닌 답", watch: -> { Account.sum(:balance) } do |was, now|
    now - was
  end

  every_step "읽는 블록이 씀", watch: -> { Account.first.touch; Account.sum(:balance) } do |was, now|
    now >= was
  end

  never_decreases "견줄 수 없는 값" do
    Account.where("balance > 1").maximum(:balance)
  end

  never_decreases "문자열을 견줌" do
    "잔액 #{Account.first.balance}"
  end

  never_decreases "바뀌지 않는 문자열" do
    Account.first.user.name
  end

  never_decreases "배열을 견줌" do
    Account.pluck(:balance)
  end

  every_step "견주다가 예외", watch: -> { Account.sum(:balance) } do |was, now|
    now.fetch(:balance) >= was
  end

  never_decreases "멀쩡한 성질" do
    Account.sum(:balance)
  end
end
