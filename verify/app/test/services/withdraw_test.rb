require "test_helper"

class WithdrawTest < ActiveSupport::TestCase
  test "takes the money out and writes one audit event" do
    account = accounts(:alice)

    assert_difference -> { AuditEvent.count }, 1 do
      Withdraw.call(account: account, amount: 30)
    end
    assert_equal 70, account.reload.balance
    assert_equal 30, AuditEvent.last.amount
  end

  test "rejects more than the balance, and writes nothing" do
    account = accounts(:bob)

    assert_no_difference -> { AuditEvent.count } do
      assert_raises(Withdraw::Rejected) { Withdraw.call(account: account, amount: 21) }
    end
    assert_equal 20, account.reload.balance
  end

  test "rejects amounts that are not positive integers" do
    assert_raises(Withdraw::Rejected) { Withdraw.call(account: accounts(:alice), amount: 0) }
    assert_raises(Withdraw::Rejected) { Withdraw.call(account: accounts(:alice), amount: 1.5) }
  end
end
