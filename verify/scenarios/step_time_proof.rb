# 시각도 견줄 수 있다: 나중에 쓴 것이 더 나중 시각을 갖는다. 시계가 흐르는 폭을 바꿔도 같다.
class StepTimeProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  action :rename, title: %w[Diary Journal] do |title:|
    @document.update!(title: title)
  end

  never_decreases "고친 시각은 뒤로 가지 않는다" do
    Document.maximum(:updated_at)
  end

  every_step "만든 시각은 바뀌지 않는다", watch: -> { Document.pluck(:id, :created_at).to_h } do |was, now|
    was.all? { |id, created| now[id] == created }
  end

  sometimes "제목이 바뀐다" do
    Document.where(title: "Journal").exists?
  end
end
