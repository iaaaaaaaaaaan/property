# verify/scenarios/pace_counterexample_proof.rb와 같은 성질이고, setup이 회원 300명을 먼저 만든다는 것만 다르다.
# 실제 앱에서는 문서를 만든 뒤 한참 있다가 고치므로 이 성질은 깨지지 않는다: 1마이크로초씩 흐르는 시계에서만
# 나오는 "같은 밀리초"를 반례라고 하면 안 된다.
class CrowdedCounterexampleProof < Proven::Proof
  setup do
    300.times { |number| User.create!(name: "member#{number}") }
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  always "고친 문서의 고친 시각은 만든 시각과 다른 밀리초에 있다" do
    document = Document.first
    document.updated_at == document.created_at || document.updated_at.floor(3) != document.created_at.floor(3)
  end
end
