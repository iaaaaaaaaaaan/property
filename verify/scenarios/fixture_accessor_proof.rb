# fixture를 쓰는 테스트에서 하던 대로 users(:alice)를 부른 증명. 증명은 fixture를 불러오지 않는다:
# 그 이름이 무엇이고 대신 어떻게 쓰면 되는지를 알려 줘야 한다.
class FixtureAccessorProof < Proven::Proof
  setup do
    @alice = users(:alice)
  end

  always "alice가 있다" do
    @alice.present?
  end
end
