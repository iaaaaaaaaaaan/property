# Proven 없이, 실제 시계로: 쪽지를 쓰고, 잠그고, 고쳐 써 본다. 잠근 쪽지의 내용이 바뀌는가?
# (표에 적힌 것이 정말 암호문인지도 본다: 내용이 그대로 적혀 있으면 이 스크립트가 묻는 세계가 아니다.)
require_relative "support"

Reenact.empty!(SealedNote)
note = SealedNote.create!(body: "hi")
kept = ActiveRecord::Base.connection.select_value("SELECT body FROM sealed_notes")
abort "쪽지가 암호화되지 않았습니다: #{kept}" unless kept.start_with?('{"p":') && !kept.include?("hi\"")
note.lock!
SealedNote.find(note.id).rewrite!("yo")
Reenact.done(SealedNote.find(note.id).body != "hi")
