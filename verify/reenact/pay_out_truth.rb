# Proven 없이, 빈 테스트 DB에서: 잔액 2에서 2를 출금하고, 앱이 부팅할 때 띄운 스레드가 수수료를 걷기를 기다린다.
require_relative "support"

Reenact.empty!(User, Account)
account = Account.create!(user: User.create!(name: "alice"), balance: 2)
PayOut.call(account: account, amount: 2)
20.times do
  break if account.reload.balance.negative?

  sleep 0.1
end
Reenact.done(Account.where("balance < 0").exists?)
