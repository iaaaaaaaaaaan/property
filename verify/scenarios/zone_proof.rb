# 행동이 바꾼 시간대(Time.zone)는 요청이 끝나도 남는다. 그래서 다음 블록으로 이어진다.
class ZoneProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }

  action :move_to_seoul do
    Time.zone = "Seoul"
  end

  action :stamp do
    @a.update!(balance: Time.zone.now.utc_offset / 3600)
  end

  always "시간대는 UTC 아니면 서울이다" do
    %w[UTC Seoul].include?(Time.zone.name)
  end

  sometimes "서울 시간대에서 기록한다" do
    @a.balance == 9
  end
end
