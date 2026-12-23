# 이 성질은 Proven의 시계에서는 늘 참이다: 한 걸음이 몇 마이크로초 만에 끝나서, 문서를 만든 시각과 고친 시각이 같은 밀리초에 있다.
# 실제 앱에서는 거의 늘 거짓이다. 앱(여기서는 확인 블록)이 같은 초 안의 두 시각에서 앞뒤 순서가 아닌 것(밀리초로 깎은 값)을 읽고 있다.
# 시계가 흐르는 폭을 바꿔 같은 상태까지 다시 걸어가 보면 답이 달라지므로, 증명됐다고 하지 않는다.
class PaceWalkProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  always "고친 시각과 만든 시각은 같은 밀리초에 있다" do
    document = Document.first
    document.updated_at.floor(3) == document.created_at.floor(3)
  end
end
