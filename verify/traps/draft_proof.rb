# 고친 초안을 보관해도 사라지지 않는다. 이 앱의 초안은 시각을 초 단위로 적고(precision: 0), 고친 적이 있는지를
# updated_at > created_at 으로 안다. 같은 1초 안에서는 고쳐도 두 시각이 같아서, 고친 초안을 지워 버리는 버그가 보이지 않는다.
class DraftProof < Proven::Proof
  setup do
    Draft.create!(title: "a")
  end

  action :edit, title: %w[a b] do |title:|
    Draft.find_by(id: 1)&.update!(title: title)
  end

  action :archive do
    Draft.find_by(id: 1)&.archive!
  end

  always "보관해도 초안은 사라지지 않는다" do
    Draft.count == 1
  end
end
