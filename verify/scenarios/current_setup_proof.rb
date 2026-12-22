# 모델 테스트의 setup 에서 하듯이 Current.user 를 정해 둔다. Current 는 블록마다 비워지므로
# 행동에서는 보이지 않는다. 말없이 넘어가지 않고 알려야 한다.
class CurrentSetupProof < Proven::Proof
  setup do
    @boss = User.create!(name: "boss", admin: true)
    Current.user = @boss
  end

  action :whoami do
    assert_equal "boss", Current.user&.name
  end
end
