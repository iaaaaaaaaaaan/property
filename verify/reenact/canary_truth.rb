# Proven 없이: 잔액 1에서 2를 출금하는 한 걸음을, 백 번에 한 번 타는 새 코드가 걸릴 때까지(많아야 5000번) 해 본다.
require_relative "support"

Reenact.empty!(User, Account)
account = Account.create!(user: User.create!(name: "alice"), balance: 1)
tries = 0
until account.reload.balance.negative? || tries == 5000
  tries += 1
  begin
    Withdraw.call(account: account, amount: 2)
  rescue Withdraw::Rejected
    # 거절해도 된다
  end
end
Reenact.done(account.balance.negative?)
