# 쪽지 여섯이 찬 한 쪽은 쓴 순서대로 보여야 한다. 앱은 id(uuid_v7)의 순서로 늘어놓는다. 실제 앱에서 요청 여섯 번은 언제나
# 1밀리초 넘게 떨어져 있어서 쓴 순서대로다. 탐색에서는 여섯 id가 모두 같은 초를 담아 순서가 무작위다.
class JottingPageProof < Proven::Proof
  opaque_tokens

  action(:write) { post "/jottings" }

  bound("쪽지는 여섯까지") { Jotting.count <= 6 }

  always("다 찬 한 쪽은 쓴 순서대로 보인다") { Jotting.count < 6 || Jotting.timeline.pluck(:number) == [1, 2, 3, 4, 5, 6] }
end
