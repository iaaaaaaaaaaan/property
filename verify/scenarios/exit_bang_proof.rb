# 행동이 프로세스를 그 자리에서 끝낸다(exit!). 판정을 낼 수 없으니 그렇다고 말하고, DB는 원래대로 돌려놓아야 한다.
class ExitBangProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action(:quit) { @a.update!(balance: -1); exit!(0) }
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
