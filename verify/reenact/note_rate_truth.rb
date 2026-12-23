# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 한 초 안에 메모 셋을 쓰려 한다. 셋째는 거절되어야 한다(한 초에 둘까지).
require_relative "support"

Reenact.empty!(Note)
Reenact.early_in_a_second
%w[a b a].each do |body|
  Note.write!(body)
rescue Note::TooFast
  # 거절해도 된다
end
Reenact.done(Note.pluck(:written_at).group_by(&:to_i).values.any? { |notes| notes.size > 2 })
