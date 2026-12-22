class BadUtf8Proof < Proven::Proof
  setup { @d = Document.create!(owner: User.create!(name: "a"), title: "t", body: "ok") }
  action(:upload) { @d.update_columns(body: "\xFF\xFE".b) }
  sometimes("본문이 바뀐다") { Document.where(body: "ok").none? }
end
