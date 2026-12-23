# 이 행동은 연달아 읽은 두 시각 사이의 거리를 마이크로초로 재서, 그 값에 따라 다르게 적는다. Proven의 시계에서
# 그 거리는 "그 사이에 시계를 몇 번 읽었나"일 뿐이고, 실제 앱에서는 실행할 때마다 달라진다.
# 그런 코드가 있는 세계는 다 봤다고 말할 수 없다.
class StrideProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :measure do
    first = Time.current
    second = Time.current
    @document.update_columns(body: ((second - first) * 1_000_000).round == 1 ? "steady" : "uneven")
  end

  always "문서가 있다" do
    Document.exists?
  end
end
