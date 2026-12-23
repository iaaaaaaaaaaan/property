# 스레드가 끝났는지를 sleep으로 살피는 행동. Proven에서 sleep은 시간이 흐른 것으로 치는데, 1초보다 짧은 길이는
# 시계가 담지 못한다: 판정하지 않고, join을 쓰라고 알려 준다.
class SleepPollProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :deposit_in_background do
    next if @account.reload.balance >= 2

    worker = Thread.new { Account.find(@account.id).increment!(:balance) }
    sleep 0.01 while worker.alive?
  end

  always "잔액은 2를 넘지 않는다" do
    Account.sum(:balance) <= 2
  end
end
