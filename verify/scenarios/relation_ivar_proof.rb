# 테스트에서 하듯 setup에서 질의를 변수에 담았다: 왜 안 되는지와 두 가지 길을 알려 준다.
class RelationIvarProof < Proven::Proof
  setup do
    User.create!(name: "root", admin: true)
    @admins = User.where(admin: true)
  end

  always "관리자가 있다" do
    @admins.any?
  end
end
