# 고친 밑그림을 보관해도 사라지지 않는다. 이 앱은 만든 지 0.5초가 넘어서 고친 것만 '고쳤다'고 본다
# (updated_at - created_at > 0.5). 탐색의 시계에서는 두 시각이 몇 마이크로초 떨어져 있을 뿐이다.
class SketchProof < Proven::Proof
  setup do
    Sketch.create!(title: "a")
  end

  action :edit, title: %w[a b] do |title:|
    Sketch.find_by(id: 1)&.update!(title: title)
  end

  action :archive do
    Sketch.find_by(id: 1)&.archive!
  end

  always "보관해도 밑그림은 사라지지 않는다" do
    Sketch.count == 1
  end
end
