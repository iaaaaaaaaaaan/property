require_relative "../fizzy_world"

# revoke_proof.rb와 같은 세계, 같은 걸음이다. 보드를 레코드가 아니라 이름으로 고르는 것만 다르다.
class MinRevokeByNameProof < Proven::Proof
  include FizzyWorld
  opaque_tokens

  setup do
    account, @owner = create_account
    @mia = create_user(account, "Mia")
    acting_as(@owner) do
      home = Board.create!(name: "Home", creator: @owner)
      Board.create!(name: "Secret", creator: @owner)
      give_access(home, @mia)
    end
  end

  action(:revoke, board: %w[ Home Secret ]) { |board:| acting_as(@owner) { Board.find_by!(name: board).accesses.revoke_from(@mia) } }

  always("Olive는 두 보드에 권한이 있다") { Access.where(user: @owner).count == 2 }
end
