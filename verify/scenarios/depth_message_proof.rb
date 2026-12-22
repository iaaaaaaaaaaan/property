# "잔액은 100 미만" is false after ONE step (set 100), but that state is outside the bound.
class DepthMessageProof < Proven::Proof
  budget states: 8
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 0) }
  action(:jump) { @a.update!(balance: 100) }
  action(:inc) { @a.update!(balance: @a.balance + 1) }
  bound("잔액 50 이하") { Account.maximum(:balance) <= 50 }
  always("잔액은 100 미만이다") { Account.maximum(:balance) < 100 }
  sometimes("잔액이 40이 된다") { Account.exists?(balance: 40) }
end
