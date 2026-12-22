# Proven을 쓰지 않고, 앱 코드만으로 반례의 걸음을 그대로 밟는다.
require_relative "support"

Reenact.empty!(User, Account, AuditEvent)
account = Account.create!(user: User.create!(name: "alice"), balance: 3)
mail = "ActionMailer::MailDeliveryJob"
broken = false

Reenact.recipe.each do |step|
  next Reenact.work(step) if step.key?("job")
  abort "모르는 행동: #{step["action"]}" unless step["action"] == "withdraw"

  amount = step.fetch("args").fetch("amount")
  accepted = amount.positive? && amount <= account.reload.balance
  mails = Reenact.waiting(mail)
  begin
    Withdraw.call(account: account, amount: amount)
  rescue Withdraw::Rejected
  end
  broken ||= Reenact.waiting(mail) - mails != (accepted ? 1 : 0)
end

violated =
  case Reenact.property
  when "잔액은 음수가 되지 않는다" then Account.where("balance < 0").exists?
  when "빠져나간 돈은 빠짐없이 감사 기록에 남는다" then AuditEvent.sum(:amount) != 3 - account.reload.balance
  when "행동 withdraw 안의 단언은 언제나 통과한다" then broken
  else abort "모르는 성질: #{Reenact.property}"
  end
Reenact.done(violated)
