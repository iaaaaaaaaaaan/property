# 앱의 테스트가 쓰는 도우미를 class ActiveSupport::TestCase 안에 정의해 두었다(test/test_helper.rb에서 흔히 하듯).
# 증명은 테스트 클래스가 아니어서 그 메서드가 없다. 어디에 정의된 무엇인지, 어떻게 쓰는지 알려 준다.
class ActiveSupport::TestCase
  def proven_scenario_make_user(name) = User.create!(name: name)
end

class TestHelperMethodProof < Proven::Proof
  setup { @alice = proven_scenario_make_user("alice") }

  always "사용자가 있다" do
    User.exists?
  end
end
