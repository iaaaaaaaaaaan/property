# 초대는 한 번만 쓰인다. 초대의 코드는 실행할 때마다 새로 뽑지만 짧다(16진수 여섯 자리): '매번 새롭고 서로 다른 값'으로 칠 수 없다.
class InviteOpaqueProof < Proven::Proof
  opaque_tokens

  action(:invite) { Invite.create! }
  action(:redeem, code: -> { Invite.pluck(:code) }) { |code:| Invite.redeem!(code) }

  bound("초대는 2건까지") { Invite.count <= 2 }

  always("초대는 한 번만 쓰인다") { Invite.where("uses > 1").none? }
end
