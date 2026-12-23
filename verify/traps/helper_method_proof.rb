# The app's tests keep a helper in test/test_helper.rb, inside class ActiveSupport::TestCase.
# A proof written the way those tests are written calls it.
class HelperMethodProof < Proven::Proof
  setup { @alice = make_user("alice") }

  action :rename do
    @alice.update!(name: "alice2") if @alice.name == "alice"
  end

  always "사용자는 하나다" do
    User.count == 1
  end
end
