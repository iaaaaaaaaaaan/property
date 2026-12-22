# Takes money out of an account, writes exactly one audit event for it,
# and lets the owner know by mail.
class Withdraw
  class Rejected < StandardError; end

  def self.call(account:, amount:)
    raise Rejected, "amount must be a positive integer" unless amount.is_a?(Integer) && amount.positive?

    account.with_lock do
      raise Rejected, "insufficient funds" if account.balance < amount

      account.update!(balance: account.balance - amount)
    end
    AuditEvent.create!(kind: "withdraw", account_id: account.id, amount: amount)
    AccountMailer.withdrawal(account, amount).deliver_later
  end
end
