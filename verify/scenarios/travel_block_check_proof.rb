# 확인 블록에서 Rails 테스트처럼 travel_to(시각) do ... end 로 "나중에도 참인가"를 본다.
# 앱은 올바르다: 아무 행동도 잔액을 바꾸지 않는다.
class TravelBlockCheckProof < Proven::Proof
  setup do
    Account.create!(user: User.create!(name: "alice"), balance: 7)
  end

  action :look, account: Account do |account:|
    account.reload
  end

  always "이틀 뒤에도 잔액의 합은 7이다" do
    travel_to 2.days.from_now do
      Account.sum(:balance) == 7
    end
  end

  always "지금은 실행을 시작한 그 시각이다" do
    Time.current.to_i == Account.first.created_at.to_i
  end
end
