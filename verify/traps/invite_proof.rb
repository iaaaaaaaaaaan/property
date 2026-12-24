# 같은 증명을, 가정을 적지 않고.
class InviteProof < Proven::Proof
  action(:invite) { Invite.create! }
  action(:redeem, code: -> { Invite.pluck(:code) }) { |code:| Invite.redeem!(code) }

  bound("초대는 2건까지") { Invite.count <= 2 }

  always("초대는 한 번만 쓰인다") { Invite.where("uses > 1").none? }
end
