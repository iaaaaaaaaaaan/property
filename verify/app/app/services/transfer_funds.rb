# Moves money between two accounts, or raises Rejected and changes nothing.
class TransferFunds
  class Rejected < StandardError; end

  def self.call(...)
    new(...).call
  end

  def initialize(source:, destination:, amount:)
    @source_id = source.id
    @destination_id = destination.id
    @amount = amount
  end

  def call
    raise Rejected, "amount must be a positive integer" unless @amount.is_a?(Integer) && @amount.positive?
    raise Rejected, "cannot transfer to the same account" if @source_id == @destination_id

    Account.transaction do
      source = Account.lock.find(@source_id)
      destination = Account.lock.find(@destination_id)
      raise Rejected, "insufficient funds" if source.balance < @amount

      source.update!(balance: source.balance - @amount)
      destination.update!(balance: destination.balance + @amount)
      Transfer.create!(source: source, destination: destination, amount: @amount)
    end
  end
end
