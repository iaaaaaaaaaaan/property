# Proven 없이, 실제 시계로: 회원 300명과 문서를 만들고, 조금 뒤에 문서를 고친다(touch).
# "고친 문서의 고친 시각은 만든 시각과 다른 밀리초에 있다"가 깨지는가.
require_relative "support"

Reenact.empty!(User, Document)
300.times { |number| User.create!(name: "member#{number}") }
document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
sleep 0.05
document.touch
document = Document.first
Reenact.done(document.updated_at != document.created_at && document.updated_at.floor(3) == document.created_at.floor(3))
