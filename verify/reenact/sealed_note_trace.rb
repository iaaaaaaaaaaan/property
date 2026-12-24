# Proven이 찾은 반례의 걸음(write, lock, rewrite)을, Proven 없이 실제 앱에서 그대로 밟는다. 걸음마다 그 앞에 잠겨 있던 쪽지의
# 내용이 걸음 뒤에도 그대로인지 본다.
require_relative "support"

Reenact.empty!(SealedNote)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "잠근 쪽지는 그대로다"
locked = -> { SealedNote.where(locked: true).to_h { |note| [note.id, note.body] } }
changed = false
Reenact.recipe.each do |step|
  was = locked.call
  note = -> { SealedNote.find(step.fetch("args").fetch("note").fetch("id")) }
  case step.fetch("action")
  when "write" then SealedNote.create!(body: "hi")
  when "lock" then note.call.lock!
  when "rewrite" then note.call.rewrite!("yo")
  else abort "모르는 행동: #{step["action"]}"
  end
  now = locked.call
  changed ||= was.any? { |id, body| now[id] != body }
end
Reenact.done(changed)
