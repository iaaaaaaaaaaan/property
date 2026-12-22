# An assertion inside an action fails, but the failing run lands outside the bound.
class CutAssertProof < Proven::Proof
  setup { User.create!(name: "u0") }

  action :sign_up do
    User.create!(name: "u#{User.count}")
    assert_operator User.count, :<=, 2, "사용자가 2명을 넘었다"
  end

  bound("사용자는 2명까지") { User.count <= 2 }
  always("사용자가 있다") { User.exists? }
end
