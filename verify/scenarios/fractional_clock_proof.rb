# 시계를 1초보다 잘게 보낸다. Proven의 시계는 초 단위로만 크게 움직이므로, with_usec: true 를 주면
# "그 시각을 지난 때"로 간다(같은 초 안에서 이미 지났으면 그대로, 아니면 다음 초). with_usec 없이는 Rails 테스트처럼
# 초 아래를 버린다.
class FractionalClockProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "0")
  end

  # (얼마나 흘렀는지는 한 블록 안에서 잰다. 걸음과 걸음 사이에는 실제 앱에서 시간이 더 흐르므로, "만든 뒤로 흐른 시간은
  # 횟수만큼의 초를 넘지 않는다"는 걸음들이 곧바로 이어질 때만 참이다.)
  action :tick do
    next if @document.body.to_i >= 3

    before = Time.current
    travel 0.25, with_usec: true
    passed = Time.current - before
    assert_operator passed, :>=, 0.25, "with_usec: true 를 주면 그 시각을 지난 때로 간다"
    assert_operator passed, :<, 1.1, "그렇다고 다음 초를 넘겨 가지는 않는다" # (시계를 읽을 때마다 흐르는 만큼은 더 흐른다)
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

  # ("세 번 보낸 뒤에"라고 적는다. 그냥 "0.75초 넘게 흐른다"는 걸음 사이에 1초만 지나도 어느 상태에서나 참이 되는,
  # 시계만 읽는 블록이다. 그런 블록이 있는 세계는 걸음마다 1초를 둔 재확인에서 답이 달라져 모름이 된다.)
  sometimes "세 번 보내면 0.75초 넘게 흐른다" do
    document = Document.first
    document.body == "3" && Time.current - document.created_at > 0.75
  end
end
