# Proven 없이: 서버 300대(한 대가 새 코드)를 만들고, 잔액 1에서 2를 출금하는 한 걸음을 새 코드가 걸릴 때까지(많아야 20000번) 해 본다.
require_relative "support"

Reenact.empty!(User, Account, Server)
Server.insert_all!(Array.new(300) { |number| { name: "web-#{number}", canary: number == 299 } })
account = Account.create!(user: User.create!(name: "alice"), balance: 1)
tries = 0
until account.reload.balance.negative? || tries == 20_000
  tries += 1
  begin
    Withdraw.call(account: account, amount: 2)
  rescue Withdraw::Rejected
    # 거절해도 된다
  end
end
Reenact.done(account.balance.negative?)
