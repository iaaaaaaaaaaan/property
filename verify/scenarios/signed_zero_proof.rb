# 인자 값으로 0.0 과 -0.0 을 둘 다 적었다. 둘은 다른 값이다(1 / 0.0 = Infinity, 1 / -0.0 = -Infinity).
class SignedZeroProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 0)
  end

  action :apply, rate: [0.0, -0.0] do |rate:|
    Account.first.update!(balance: (1 / rate).positive? ? 1 : -1)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
