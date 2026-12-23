# waiting_room_proof.rb와 같은 앱. 이 세계에는 시간이 흐르는 걸음이 하나 있다: 문을 닫는 걸음(1시간이 지나고, 그 뒤로는
# 아무도 오지 않는다). 시간이 흐르기는 하지만 '아무 때나 밟을 수 있는, 시간만 보내는 걸음'은 아니다: 두 사람이 서로 다른
# 초에 오는 실행은 탐색에 없다. 그런 세계도 걸음마다 1초를 두고 다시 걸어 봐야 한다.
class WaitingRoomClosingProof < Proven::Proof
  setup { @closed = false }

  action(:arrive) { Patient.arrive! unless @closed }
  action(:call_next) { Patient.call_next! }

  action :close do
    next if @closed

    travel 1.hour
    @closed = true
  end

  always "문을 닫는 세계에서도, 먼저 온 사람이 기다리는데 나중에 온 사람을 부르지 않는다" do
    called = Patient.where(status: "called").maximum(:id).to_i
    Patient.where(status: "waiting").where("id < ?", called).none?
  end

  bound "세 사람까지" do
    Patient.count <= 3
  end
end
