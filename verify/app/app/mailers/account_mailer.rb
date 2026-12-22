class AccountMailer < ApplicationMailer
  # Tells the owner that money left their account.
  def withdrawal(account, amount)
    @account = account
    @amount = amount
    mail to: "#{account.user.name}@example.com", subject: "Withdrawal of #{amount}"
  end
end
