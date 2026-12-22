require "test_helper"

class TransferFundsTest < ActiveSupport::TestCase
  test "moves money and writes a ledger entry" do
    assert_difference -> { Transfer.count } => 1 do
      TransferFunds.call(source: accounts(:alice), destination: accounts(:bob), amount: 30)
    end

    assert_equal 70, accounts(:alice).reload.balance
    assert_equal 50, accounts(:bob).reload.balance
  end

  test "rejects a transfer larger than the balance" do
    assert_raises TransferFunds::Rejected do
      TransferFunds.call(source: accounts(:bob), destination: accounts(:alice), amount: 21)
    end

    assert_equal 20, accounts(:bob).reload.balance
  end

  test "rejects non-positive amounts and transfers to the same account" do
    assert_raises(TransferFunds::Rejected) { TransferFunds.call(source: accounts(:alice), destination: accounts(:bob), amount: 0) }
    assert_raises(TransferFunds::Rejected) { TransferFunds.call(source: accounts(:alice), destination: accounts(:alice), amount: 5) }
  end
end
