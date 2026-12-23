# waiting_room_proof.rb와 같은 대기실. 보고서가 알려 준 대로 '기다리는 걸음'을 적었다: 그러면 걸음과 걸음 사이에
# 시간이 흐르는 실행이 탐색에 들어온다. 시계가 끝없이 흐르지 않도록 범위도 정한다.
class WaitingRoomWaitProof < Proven::Proof
  clock Time.utc(2030, 1, 1)

  action(:arrive) { Patient.arrive! }
  action(:call_next) { Patient.call_next! }
  action(:wait) { travel 1.second }

  always "기다리는 걸음이 있는 세계에서, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" do
    called = Patient.where(status: "called").maximum(:id).to_i
    Patient.where(status: "waiting").where("id < ?", called).none?
  end

  bound "두 사람까지" do
    Patient.count <= 2
  end

  bound "2초까지만" do
    Time.current < Time.utc(2030, 1, 1, 0, 0, 2)
  end
end
