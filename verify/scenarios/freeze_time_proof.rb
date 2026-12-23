# Rails 테스트에서 하듯 freeze_time을 부른다. Proven의 시계는 멈추지 않으므로, 거절하고 까닭을 알려 준다.
class FreezeTimeProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }

  action :stamp do
    freeze_time
    @a.touch
  end

  always "계좌가 있다" do
    Account.exists?
  end
end
