class AuditTimeProof < Proven::Proof
  budget seconds: 1
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }
  action(:set, balance: 0..1) { |balance:| sleep 0.2; @a.update!(balance: balance) }
  always("계좌가 있다") { Account.exists? }
end
