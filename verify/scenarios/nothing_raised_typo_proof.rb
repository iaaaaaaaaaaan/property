# assert_nothing_raised 안에서 난 예외가 증명 자신의 것이다(없는 메서드를 불렀다). 앱이 한 일이 아니므로
# 단언이 깨졌다고 - 반례라고 - 하지 않는다.
class NothingRaisedTypoProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 1)
    Account.create!(user: User.create!(name: "bob"), balance: 0)
  end

  action :transfer do
    assert_nothing_raised { trasnfer_one }
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
