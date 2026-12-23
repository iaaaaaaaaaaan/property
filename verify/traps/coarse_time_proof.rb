# 알림(notices)의 sent_at 열은 초 단위(datetime precision: 0)로 선언되어 있다. 이 증명은 시계를 보내지 않는다.
# Proven의 시계는 1마이크로초씩 흐를 뿐이라, 이 열에서는 모든 알림이 같은 시각을 갖는다. "가장 최근 알림"을
# 이 열로 고르는 코드는 실제와 다르게 실행됐을 수 있으므로, 그 결과는 증명도 반례도 아니다.
class CoarseTimeProof < Proven::Proof
  action :send_notice, text: %w[a b] do |text:|
    Notice.create!(text: text, sent_at: Time.current) if Notice.count < 2
  end

  always "가장 최근 알림은 가장 나중에 보낸 알림이다" do
    Notice.latest == Notice.order(:id).last
  end
end
