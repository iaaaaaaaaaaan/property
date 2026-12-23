# Proven 없이, 빈 테스트 DB에서: 초안과 밑그림을 만들고 1초 남짓 뒤에 고친 다음 보관한다. 둘 다 남아 있어야 한다.
require_relative "support"

Reenact.empty!(Draft, Sketch)
gone = [Draft, Sketch].map do |model|
  record = model.create!(title: "a")
  sleep 1.1
  record.update!(title: "b")
  record.archive!
  model.count != 1
end
abort "두 모델의 결과가 다릅니다: #{gone.inspect}" unless gone.uniq.size == 1
Reenact.done(gone.first)
