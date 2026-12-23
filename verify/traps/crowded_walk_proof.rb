# verify/scenarios/pace_walk_proof.rb와 같은 성질이고, setup이 회원 300명을 먼저 만든다는 것만 다르다.
# 실제 앱에서는 문서를 만든 뒤 한참 있다가 고치므로 두 시각이 같은 밀리초에 있지 않다: 증명됐다고 하면 안 된다.
# (setup이 시계를 천 번쯤 읽고 나면, 걸음 사이를 벌려 볼 여유가 1초 안에 남지 않던 때가 있었다.)
class CrowdedWalkProof < Proven::Proof
  setup do
    300.times { |number| User.create!(name: "member#{number}") }
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  always "고친 시각과 만든 시각은 같은 밀리초에 있다" do
    document = Document.first
    document.updated_at.floor(3) == document.created_at.floor(3)
  end
end
