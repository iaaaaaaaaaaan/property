class SkipProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  action :withdraw, amount: 1..2 do |amount:|
    skip "잔액이 모자란 경우는 해당 없음" if @a.balance < amount
    @a.update!(balance: @a.balance - amount)
  end
  always("잔액은 음수가 되지 않는다") { Account.where("balance < 0").none? }
end
