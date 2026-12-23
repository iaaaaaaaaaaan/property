# Proven 없이, 빈 테스트 DB에서: 잔액이 2인 계좌에서 2를 이체한다. 규칙으로는 되는 이체다(잔액을 넘지 않는다).
# 앱이 거절하면 깨진 것이다.
require_relative "support"

Reenact.empty!(User, Account, Transfer)
alice = Account.create!(user: User.create!(name: "alice"), balance: 2)
bob = Account.create!(user: User.create!(name: "bob"), balance: 1)
refused =
  begin
    TransferFunds.call(source: alice, destination: bob, amount: 2)
    false
  rescue TransferFunds::Rejected
    true
  end
abort "거절했는데 잔액이 바뀌었습니다" if refused && [alice.reload.balance, bob.reload.balance] != [2, 1]
Reenact.done(refused)
