# 함정 앱: events.logged_at 은 데이터베이스가 채운다(DEFAULT CURRENT_TIMESTAMP).
# 데이터베이스의 시계는 Proven 이 멈춰 둔 시계를 따르지 않는다. "증명됨"이 나오면 안 된다.
class DbclockProof < Proven::Proof
  setup do
    User.create!(name: "alice")
  end

  action :log, user: User do |user:|
    Event.create!(name: "seen #{user.name}") if Event.none?
  end

  always "기록된 시각이 지금보다 나중일 수는 없다" do
    Event.all.all? { |event| event.logged_at <= Time.current }
  end
end
