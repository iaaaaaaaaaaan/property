require_relative "../fizzy_world"

# 앱이 보드 접근 권한을 주는 길은 하나(board.accesses.grant_to)이고 insert_all이다: created_at을 데이터베이스의 시계가 채운다.
class MinGrantToProof < Proven::Proof
  include FizzyWorld
  opaque_tokens

  setup do
    account, @owner = create_account
    @mia = create_user(account, "Mia")
    acting_as(@owner) { @board = Board.create!(name: "Home", creator: @owner) }
  end

  action(:grant) { acting_as(@owner) { @board.accesses.grant_to(@mia) } }

  always("한 사람은 한 보드에 권한을 한 번만 갖는다") { Access.group(:board_id, :user_id).having("COUNT(*) > 1").count.empty? }
end
