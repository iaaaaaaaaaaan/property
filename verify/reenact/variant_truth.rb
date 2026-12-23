# Proven 없이, 실제 시계로: 문서를 하나 만든다. A안인가. 실제 시계의 마이크로초는 짝수일 때도 홀수일 때도 있으므로
# 여러 번 해 본다(매번 빈 표에서). 한 번이라도 B안이 나오면 "언제나 A안"은 실제 앱에서 깨지는 성질이다.
require_relative "support"

Reenact.empty!(User, Document)
violated = false
64.times do
  owner = User.create!(name: "owner")
  document = Document.create!(owner: owner, title: "Diary", body: "new")
  violated ||= document.variant != "A"
  document.destroy!
  owner.destroy!
  break if violated
end
Reenact.done(violated)
