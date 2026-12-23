# 시계를 1초보다 잘게 보낸다. Proven의 시계는 초 단위로만 크게 움직이므로, with_usec: true 를 주면
# "그 시각을 지난 때"로 간다(같은 초 안에서 이미 지났으면 그대로, 아니면 다음 초). with_usec 없이는 Rails 테스트처럼
# 초 아래를 버린다.
class FractionalClockProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "0")
  end

  action :tick do
    next if @document.body.to_i >= 3

    travel 0.25, with_usec: true
    @document.update!(body: (@document.body.to_i + 1).to_s)
  end

  action :truncated do
    before = Time.current
    travel 0.25
    assert_equal before.to_i, Time.current.to_i, "with_usec 없이 1초보다 짧게 보내면 같은 초에 머문다"
    assert_operator Time.current, :>, before, "그래도 시계는 뒤로 가지 않는다"
  end

  always "시계는 문서에 적힌 횟수만큼 0.25초 이상 흘렀다" do
    document = Document.first
    Time.current - document.created_at >= document.body.to_i * 0.25
  end

  always "흐른 시간은 횟수만큼의 초를 넘지 않는다" do
    document = Document.first
    Time.current - document.created_at < document.body.to_i + 1
  end

  sometimes "0.75초 넘게 흐른다" do
    Time.current - Document.first.created_at > 0.75
  end
end
