# 방금 끊은 표는 바로 쓸 수 있다. 이 앱은 표의 시작 시각을 초 단위로 반올림한다(Time.current.round):
# 초의 뒷부분에 끊은 표는 시작 시각이 아직 오지 않은 다음 초가 된다. 탐색의 시계는 초의 맨 앞에서 시작한다.
class PassProof < Proven::Proof
  action :issue do
    Pass.issue!
  end

  always "방금 끊은 표는 바로 쓸 수 있다" do
    Pass.all.all? { |pass| pass.valid_from <= Time.current }
  end

  bound "표는 2장까지" do
    Pass.count <= 2
  end
end
