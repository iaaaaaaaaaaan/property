# Proven 없이, 실제 시계로: 문서를 만들고, 조금 뒤에 고치고(touch), 보관한다. 문서가 남아 있어야 한다.
require_relative "support"

Reenact.empty!(User, Document)
document = Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "new")
sleep 0.05 # 사람이 문서를 고치기까지 걸리는 시간
document.touch
document.archive!
Reenact.done(Document.count != 1)
