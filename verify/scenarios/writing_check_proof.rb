# 확인 블록이 상태를 바꾸려 한다. 확인은 읽기만 해야 한다.
class WritingCheckProof < Proven::Proof
  setup do
    @alice = User.create!(name: "alice")
  end

  always "계좌가 있다" do
    Account.create!(user: @alice, balance: 1)
    Account.exists?
  end
end
