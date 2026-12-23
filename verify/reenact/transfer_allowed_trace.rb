# Proven이 찾은 반례의 걸음을, Proven 없이 앱 코드만으로 그대로 밟는다. 규칙으로 되는 이체(다른 계좌로, 잔액 이하)를
# 앱이 거절하면 깨진 것이다. 거절해야 할 이체를 받아 줘도 깨진 것이다.
require_relative "support"

Reenact.empty!(User, Account, Transfer)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "행동 transfer 안의 단언은 언제나 통과한다"
Account.create!(user: User.create!(name: "alice"), balance: 2)
Account.create!(user: User.create!(name: "bob"), balance: 1)

broken = false
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "transfer"
  abort "앞선 걸음에서 이미 깨졌습니다" if broken

  arguments = step.fetch("args")
  from = Account.find(arguments.fetch("from").fetch("id"))
  to = Account.find(arguments.fetch("to").fetch("id"))
  amount = arguments.fetch("amount")
  allowed = from != to && amount <= from.balance
  refused =
    begin
      TransferFunds.call(source: from, destination: to, amount: amount)
      false
    rescue TransferFunds::Rejected
      true
    end
  broken = allowed == refused
end
Reenact.done(broken)
