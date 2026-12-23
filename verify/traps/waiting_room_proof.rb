# 먼저 온 사람을 먼저 부른다. 온 시각은 초 단위의 Unix 시각으로 적는다(Time.current.to_i).
# 이 앱은 맨 나중에 온 사람을 부른다. 탐색의 시계에서는 모든 걸음이 같은 1초 안에 있어서 온 시각이 모두 같고,
# 그러면 데이터베이스는 먼저 온 사람을 돌려준다: 걸음 사이에 1초만 지나도 드러나는 버그가 탐색에서는 보이지 않는다.
class WaitingRoomProof < Proven::Proof
  action(:arrive) { Patient.arrive! }
  action(:call_next) { Patient.call_next! }

  always "먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" do
    called = Patient.where(status: "called").maximum(:id).to_i
    Patient.where(status: "waiting").where("id < ?", called).none?
  end

  bound "세 사람까지" do
    Patient.count <= 3
  end
end
