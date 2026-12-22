# 확인 블록이 인스턴스 변수를 바꾼다. 확인은 읽기만 해야 한다.
class IvarInCheckProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5); @seen = 0 }
  action(:set, balance: 1..2) { |balance:| @a.update!(balance: balance) }
  always("잔액은 양수다") { @seen += 1; @a.balance.positive? }
end
