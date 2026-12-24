# 방문을 적으면 앱이 그것을 알리고(Rails.event), 앱의 구독자가 그 이벤트에 찍힌 시각을 방문을 적은 시각과 견준다.
# 이벤트는 방문을 적은 뒤에 알리므로, 찍힌 시각이 방문을 적은 시각보다 앞설 수는 없다.
class VisitProof < Proven::Proof
  setup { @started = Time.current }

  action(:visit) { Visit.record!("home") }
  action(:next_day) { travel 1.day if Time.current < @started + 1.day } # 하루 뒤까지만 가 본다

  bound("방문은 둘까지") { Visit.count <= 2 }

  always("적기도 전에 알려진 방문은 없다") { Visit.where(early: true).none? }
end
