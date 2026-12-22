# 평범한 세계. users 표가 커서(3,000행) 엔진이 DB를 읽는 데 시간이 걸린다.
# 이 증명을 돌리다가 Ctrl-C(SIGINT)를 누르면 테스트 DB는 원래대로 돌아와야 한다.
class InterruptProof < Proven::Proof
  setup do
    now = Time.current
    User.insert_all((1..3000).map { |i| { name: "user#{i}", created_at: now, updated_at: now } })
    Account.create!(user: User.first, balance: 100)
    Account.create!(user: User.second, balance: 0)
  end

  action :open, amount: 1..3 do |amount:|
    next if Transfer.exists?

    TransferFunds.call(source: Account.first, destination: Account.second, amount: amount)
  rescue TransferFunds::Rejected
  end

  action :settle do
    Transfer.delete_all
  end

  always "돈은 생기지도 사라지지도 않는다" do
    Account.sum(:balance) == 100
  end
end
