# coarse_time_proof.rb 와 같은 앱. 여기서는 알림을 보낼 때마다 시계를 1초 보낸다: 알림마다 초가 다르므로
# 초 단위 열로도 순서가 정해지고, Proven이 판정할 수 있다.
class CoarseTravelProof < Proven::Proof
  action :send_notice, text: %w[a b] do |text:|
    next if Notice.count >= 2

    travel 1.second
    Notice.create!(text: text, sent_at: Time.current)
  end

  always "가장 최근 알림은 가장 나중에 보낸 알림이다" do
    Notice.latest == Notice.order(:id).last
  end
end
