class CutRaiseProof < Proven::Proof
  setup { User.create!(name: "u0") }

  action :sign_up do
    User.create!(name: "u#{User.count}")
    raise "주문 처리 중 폭발" if User.count == 3
  end

  bound("사용자는 2명까지") { User.count <= 2 }
  always("사용자가 있다") { User.exists? }
end
