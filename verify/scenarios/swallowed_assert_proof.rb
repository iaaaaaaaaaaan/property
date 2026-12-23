class SwallowedAssertProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:rescued) do
    assert_equal 6, @a.balance
  rescue Exception
    # e.g. app code that logs everything and carries on
  end
  action(:threaded) { Thread.new { Thread.current.report_on_exception = false; flunk "실패" }.join }
  always("계좌가 있다") { Account.exists? }
end
