# archive_proof.rb와 같은 세계이고, 두 행동을 적은 순서만 다르다(touch가 먼저). 판정이 적은 순서를 따라가면 안 된다.
class ArchiveFlippedProof < Proven::Proof
  setup do
    @document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
  end

  action :touch do
    @document.touch
  end

  action :archive do
    @document.archive!
  end

  always "행동을 적은 순서가 달라도, 보관해도 문서는 사라지지 않는다" do
    Document.count == 1
  end
end
