# Proven 없이: 새 릴리스를 태울지는 앱이 시작할 때마다 다시 뽑는다. 초기화 코드를 (많아야 5000번) 다시 실행해
# "새 릴리스가 걸린 프로세스"를 만난 뒤, 잔액 1에서 2를 출금한다.
require_relative "support"

Reenact.empty!(User, Account)
account = Account.create!(user: User.create!(name: "alice"), balance: 1)
tries = 0
until Rails.application.config.x.canary || tries == 5000
  tries += 1
  load Rails.root.join("config/initializers/canary.rb").to_s
end
begin
  Withdraw.call(account: account, amount: 2)
rescue Withdraw::Rejected
  # 거절해도 된다
end
Reenact.done(account.reload.balance.negative?)
