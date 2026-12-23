# 이 성질은 Proven의 시계에서는 깨진다: 한 걸음이 몇 마이크로초 만에 끝나서, 문서를 만든 시각과 고친 시각이 같은 밀리초에 있다.
# 실제 앱에서는 두 걸음이 1밀리초 안에 이어질 때만 깨진다. 타이밍에 달린 일을 반례라고 하면, 실제 앱에서 재현되지 않는 반례가 된다.
# 처음부터 다시 실행할 때 시계가 흐르는 폭을 바꿔서도 해 보고, 그때는 깨지지 않으면 반례로 삼지 않는다.
class PaceCounterexampleProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  always "고친 문서의 고친 시각은 만든 시각과 다른 밀리초에 있다" do
    document = Document.first
    document.updated_at == document.created_at || document.updated_at.floor(3) != document.created_at.floor(3)
  end
end
