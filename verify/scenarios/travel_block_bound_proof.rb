# Rails 테스트에서 가장 흔한 꼴: travel_to(시각) do ... end / travel 1.day do ... end
# 앱에 버그가 있다고 하자: 나중에 정산하면 잔액이 음수가 된다.
class TravelBlockBoundProof < Proven::Proof
  setup do
    @start = Time.current.to_i
    Account.create!(user: User.create!(name: "alice"), balance: 1)
  end

  action :settle_later do
    travel_to 2.days.from_now do
      Account.first.update!(balance: -5)
    end
  end

  action :settle_tomorrow do
    travel 1.day do
      Account.first.update!(balance: -5)
    end
  end

  bound "일주일 안" do
    Time.current.to_i <= @start + 7 * 86_400
  end

  always "잔액은 음수가 되지 않는다" do
    Account.where("balance < 0").none?
  end
end
