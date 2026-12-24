# 바꿔 준 이용권은 없다 - 는 참이다. 바꿔 주는 걸음(trade)은 "도장이 없는데 메모가 late인" 이용권에만 있고, 메모가 late가 되는 것은
# 도장을 찍은 뒤에 본 이용권뿐이다. 다만 '도장을 찍은 적이 있다'는 것을 프로세스가 기억한다(숨은 상태). 탐색은 DB를 되돌려 가며 한
# 프로세스에서 여러 갈래를 실행하므로, 다른 갈래에서 찍은 도장 탓에 '도장 없이 late'인 세계를 보고 거기서 trade를 고른다. 처음부터
# 실행하면 그런 세계는 없고 trade는 나오지 않는다.
class PassProof < Proven::Proof
  setup { Pass.create! }

  action(:stamp, pass: Pass) { |pass:| Pass.stamp!(pass) }
  action(:look, pass: Pass) { |pass:| Pass.look!(pass) }
  action(:trade, pass: Pass.where(note: "late", level: 0)) { |pass:| pass.update!(redeemed: true) }

  always("바꿔 준 이용권은 없다") { Pass.where(redeemed: true).none? }
end
