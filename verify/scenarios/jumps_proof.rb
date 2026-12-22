class JumpsProof < Proven::Proof
  setup { @a = Account.create!(user: User.create!(name: "alice"), balance: 5) }
  case ENV["JUMP"]
  when "break" then action(:j) { break }
  when "return" then action(:j) { return }
  when "throw" then action(:j) { throw :x }
  when "check_return" then always("r") { return true }
  when "check_break" then always("b") { break true }
  when "stack" then action(:j) { f = -> { f.call }; f.call }
  end
  always("계좌가 있다") { Account.exists? }
end
