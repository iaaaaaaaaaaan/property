# 한 초에 메모는 둘까지 - 는 이 앱에서 참이다: '지금'이 초 단위라서, 같은 초에 쓴 메모는 written_at이 같고 셋째는 거절된다.
# (Time.now에 앱이 얹은 것이 사라지면 written_at이 초 아래까지 달라져, 같은 초에 셋이 써진다.)
class NoteRateProof < Proven::Proof
  action :write, body: %w[a b] do |body:|
    Note.write!(body)
  rescue Note::TooFast
    # 거절해도 된다
  end

  always "한 초에 메모는 둘까지" do
    Note.group(:written_at).count.values.all? { |count| count <= 2 } &&
      Note.pluck(:written_at).group_by(&:to_i).values.all? { |notes| notes.size <= 2 }
  end

  bound "메모는 넷까지" do
    Note.count <= 4
  end
end
