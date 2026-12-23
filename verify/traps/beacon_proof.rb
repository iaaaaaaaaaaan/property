# 살아 있다는 신호를 시각으로 적어 두는 올바른 앱. 그 시각을 date 명령으로 얻는다(둘레의 셸 스크립트와 맞추느라 그렇게 한다).
# 감독자는 신호가 2초보다 오래됐으면 다시 띄운다. 다른 프로그램이 읽는 시각은 운영체제의 시계이고 Proven의 시계가 아니다:
# travel 3.seconds 뒤에 적은 신호도 Proven의 시계로는 3초 전의 것으로 보인다.
class BeaconProof < Proven::Proof
  clock Time.utc(2030, 1, 1)

  setup do
    Beacon.create!(name: "b")
  end

  action :work_a_while do
    travel 3.seconds
    Beacon.first.beat!
    Beacon.supervise!
  end

  always "방금 신호를 보낸 것을 다시 띄우지 않는다" do
    Beacon.sum(:restarts).zero?
  end

  bound "30초까지만" do
    Time.current < Time.utc(2030, 1, 1, 0, 0, 30)
  end
end
