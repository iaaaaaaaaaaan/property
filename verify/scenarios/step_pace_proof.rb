# 이 성질은 한 걸음이 몇 마이크로초 만에 끝나는 시계에서는 늘 참이다. 실제 앱에서는 걸음들이 얼마나 빨리 이어지느냐에 달렸다.
# 시계가 흐르는 폭을 바꿔 다시 실행하면 답이 달라지므로 증명됐다고 하지 않고, 걸음 사이에 시간을 둔 실제 실행에서 깨지는 것을 찾는다.
class StepPaceProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  every_step "고친 시각은 한 걸음에 0.1밀리초 넘게 뛰지 않는다", watch: -> { Document.first.updated_at } do |was, now|
    now - was < 0.0001
  end
end
