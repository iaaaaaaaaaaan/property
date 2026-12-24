require_relative "../fizzy_world"

# 보드에서 한 사람을 내보내는 걸음 하나. 요청도 없다.
class MinRevokeProof < Proven::Proof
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

  action(:revoke, board: Board) { |board:| acting_as(@owner) { board.accesses.revoke_from(@mia) } }

  always("Olive는 두 보드에 권한이 있다") { Access.where(user: @owner).count == 2 }
end
