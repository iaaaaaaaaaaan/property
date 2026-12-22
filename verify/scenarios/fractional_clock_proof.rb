# 시계를 1초보다 잘게 움직인다. 상태를 되돌릴 때 시계도 소수점 아래까지 정확히 되돌아가야 한다.
class FractionalClockProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "0")
  end

  action :tick do
    next if @document.body.to_i >= 3

    travel 0.25, with_usec: true
    @document.update!(body: (@document.body.to_i + 1).to_s)
  end

  always "시계는 문서에 적힌 횟수만큼만 0.25초씩 흘렀다" do
    document = Document.first
    Time.current - document.created_at == document.body.to_i * 0.25
  end

  sometimes "0.75초가 흐른다" do
    Time.current - Document.first.created_at == 0.75
  end
end
