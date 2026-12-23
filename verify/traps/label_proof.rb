# 문서의 제목(문자열 열)을 두 값 가운데 하나로 바꾼다. 둘은 같은 순간을 자릿수만 다르게 적은 글자다.
# 시각처럼 보이는 글자라도 앱이 적은 그대로가 값이다: 제목이 두 번째 값이 되는 일은 분명히 일어난다.
class LabelProof < Proven::Proof
  LABELS = ["2027-01-01 10:00:00.5", "2027-01-01 10:00:00.50"].freeze

  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: LABELS.first, body: "new")
  end

  action :relabel, title: LABELS do |title:|
    @document.update_columns(title: title)
  end

  always "제목은 두 번째 값이 되지 않는다" do
    Document.where(title: LABELS.last).none?
  end
end
