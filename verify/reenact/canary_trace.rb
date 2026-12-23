# Proven이 찾은 반례의 걸음(withdraw)을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Account)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "잔액은 음수가 되지 않는다"
account = Account.create!(user: User.create!(name: "alice"), balance: 1)
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "withdraw"
  begin
    Withdraw.call(account: account, amount: 2)
  rescue Withdraw::Rejected
    # 거절해도 된다
  end
end
Reenact.done(Account.where("balance < 0").exists?)
