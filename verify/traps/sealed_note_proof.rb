# 쪽지의 내용은 암호화되어 적힌다(Active Record 암호화, encrypts :body). 같은 내용도 쓸 때마다 다른 암호문이 된다: 암호문에는
# 그때 뽑은 무작위 값(iv)이 들어 있다. 잠근 쪽지는 고쳐 쓸 수 없다.
class SealedNoteProof < Proven::Proof
  opaque_tokens

  action(:write) { SealedNote.create!(body: "hi") }
  action(:lock, note: SealedNote) { |note:| note.lock! }
  action(:rewrite, note: SealedNote) { |note:| note.rewrite!("yo") }

  bound("쪽지는 둘까지") { SealedNote.count <= 2 }

  every_step "잠근 쪽지는 그대로다", watch: -> { SealedNote.where(locked: true).to_h { |note| [note.id, note.body] } } do |was, now|
    was.all? { |id, body| now[id] == body }
  end
  always("쪽지의 내용은 읽힌다") { SealedNote.all.all? { |note| %w[hi yo].include?(note.body) } }
  sometimes("고쳐 쓴 쪽지가 있다") { SealedNote.all.any? { |note| note.body == "yo" } }
end
