# 문서를 보관해도 문서는 사라지지 않아야 한다.
# 앱은 "고친 적이 있는가"를 JSON으로 내보내는 시각(밀리초까지)이 서로 다른지로 안다. 1마이크로초씩 흐르는
# 시계에서는 만든 시각과 고친 시각이 늘 같은 밀리초에 있어서, 고친 문서를 지워 버리는 버그가 보이지 않는다.
class ArchiveProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :archive do
    @document.archive!
  end

  action :touch do
    @document.touch
  end

  always "보관해도 문서는 사라지지 않는다" do
    Document.count == 1
  end
end
