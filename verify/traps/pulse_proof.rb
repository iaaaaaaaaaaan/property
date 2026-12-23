# 작업자는 파일을 건드려서 살아 있다고 알린다(프로세스 감독 도구들이 그렇게 한다). 감독자는 파일의 시각이 2초보다
# 오래됐으면 작업자를 다시 띄운다. 올바른 앱이다. 그런데 파일의 시각은 운영체제의 시계로 찍히고 Proven의 시계를 따르지 않는다:
# travel 3.seconds 뒤에 건드린 파일도 Proven의 시계로는 3초 전의 것으로 보인다.
class PulseProof < Proven::Proof
  clock Time.utc(2030, 1, 1)

  setup do
    Worker.create!(name: "w")
  end

  action :work_a_while do
    travel 3.seconds
    Worker.first.beat!
    Worker.supervise!
  end

  always "방금 신호를 보낸 작업자를 다시 띄우지 않는다" do
    Worker.sum(:restarts).zero?
  end

  bound "30초까지만" do
    Time.current < Time.utc(2030, 1, 1, 0, 0, 30)
  end
end
