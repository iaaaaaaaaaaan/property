# 잔액은 음수가 되지 않는다. 이 앱은 출금마다 수수료 1을 걷는데, 걷는 일은 부팅할 때 띄워 둔 스레드가 뒤에서 한다
# (config/initializers/fee_collector.rb). 그 스레드는 돈이 남아 있는지 보지 않는다: 잔액 2에서 2를 출금하면 -1이 된다.
class PayOutProof < Proven::Proof
  setup do
    @account = Account.create!(user: User.create!(name: "alice"), balance: 2)
  end

  action :pay_out, amount: 1..2 do |amount:|
    PayOut.call(account: @account, amount: amount)
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
