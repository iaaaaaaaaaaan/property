# 바꿔 준 이용권은 없다 - 는 참이다. 바꿔 주는 걸음(trade)은 "프로세스가 도장을 찍은 적이 있고, 도장이 없는" 이용권에만 있는데, 이용권은
# 하나뿐이고 도장을 찍으면 그 이용권에는 도장이 있다. 다만 인자를 고르는 블록이 프로세스에 남은 것을 직접 읽는다(Pass.stamped?).
class PassProof < Proven::Proof
  setup { Pass.create! }

  action(:stamp, pass: Pass) { |pass:| Pass.stamp!(pass) }
  action(:look, pass: Pass) { |pass:| Pass.look!(pass) }
  action(:trade, pass: -> { Pass.stamped? ? Pass.where(level: 0).to_a : [] }) { |pass:| pass.update!(redeemed: true) }

  always("바꿔 준 이용권은 없다") { Pass.where(redeemed: true).none? }
end
