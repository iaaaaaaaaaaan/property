require_relative "../fizzy_world"

# 카드의 자리: 카드는 언제나 "Maybe?", 칸(column), "Not Now", "Done" 가운데 한 곳에만 있다. 자리는 열 하나가 아니라 세 곳
# (cards.column_id, card_not_nows, closures)에 나뉘어 적히므로, 옮기는 코드가 하나라도 치우기를 빠뜨리면 카드가 두 곳에 있거나 사라져 보인다.
# 작은 세계 2: 옮기기만. 댓글이 달린 카드가 Away로 갔다가 돌아온다. 둘째 이동이 남긴 작업이 도는 것과, 닫기, 미루기, 칸으로 옮기기와 섞이는 경우는 보지 않는다.
class CommentEventsProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 2400

  setup do
    @acted = @left = 0
    account, @owner = create_account
    quietly do
      Current.set(account: account, user: @owner) do
        home = Board.create!(name: "Home", creator: @owner)
        Board.create!(name: "Away", creator: @owner)
        home.columns.create!(name: "Doing")
        card = create_card(home, "Card", creator: @owner)
        card.comments.create!(creator: @owner, body: "Hello")
      end
    end
  end

  action :move, card: -> { when_settled(Card.all) }, board: ->(card:) { Board.where.not(id: card.board_id).to_a } do |card:, board:|
    act { card.move_to(board) }
    assert_equal board, Card.find(card.id).board
  end

  bound "옮기기는 두 번까지, 둘째가 남긴 작업은 그대로" do
    @acted < 2 || (@acted == 2 && pending_jobs.size == @left)
  end

  always "카드와 댓글의 활동 기록은 언제나 그 카드가 지금 있는 보드의 것이다" do
    Event.all.all? { |event| event.board_id == event.card.board_id }
  end

  sometimes("댓글이 달린 카드가 다른 보드로 옮겨 간다") { Card.joins(:board, :comments).where(boards: { name: "Away" }).exists? }
  sometimes("갔다가 돌아온다") { Event.where(action: "card_board_changed").count == 2 }

  private
    def act(&block)
      acting_as(@owner, &block)
      @acted += 1
      @left = pending_jobs.size if @acted == 2
    end
end
