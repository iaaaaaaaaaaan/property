# latest는 마지막에 쓴 메모다 - 는 이 앱에서 거짓이다: '지금'이 초 단위라서, 같은 초에 쓴 두 메모는 written_at이 같고
# 그 순서로는 어느 것이 나중인지 가릴 수 없다.
class NoteLatestProof < Proven::Proof
  action :write, body: %w[a b] do |body:|
    Note.write!(body)
  rescue Note::TooFast
    # 거절해도 된다
  end

  always "latest는 마지막에 쓴 메모다" do
    Note.latest == Note.order(:id).last
  end

  bound "메모는 셋까지" do
    Note.count <= 3
  end
end
