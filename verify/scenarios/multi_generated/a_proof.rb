class DropGoodProof < Proven::Proof
  setup { User.create!(name: "alice") }
  always("사용자가 있다") { User.exists? }
end

# Built by a helper, never given a constant: false claim, silently ignored.
[ "잔액", "재고" ].each do |what|
  Class.new(Proven::Proof) do
    setup { User.create!(name: "alice") }
    always("#{what}: 거짓") { false }
  end
end
