require_relative "../fizzy_world"

# 카드의 자리: 카드는 언제나 "Maybe?", 칸(column), "Not Now", "Done" 가운데 한 곳에만 있다. 자리는 열 하나가 아니라 세 곳
# (cards.column_id, card_not_nows, closures)에 나뉘어 적히므로, 옮기는 코드가 하나라도 치우기를 빠뜨리면 카드가 두 곳에 있거나 사라져 보인다.
# 작은 세계 1: 댓글이 없고, 사용자의 행동은 두 번까지. 첫 행동이 남긴 작업은 모든 순서로 돌지만, 둘째 행동이 남긴 작업이 도는 것은 보지 않는다.
# 세 번 이상 이어지는 행동도 보지 않는다.
class CardPlaceProof < Proven::Proof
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
        create_card(home, "Card", creator: @owner)
      end
    end
  end

  action :close, card: -> { when_settled(Card.all) } do |card:|
    act { card.close }
    assert Card.find(card.id).closed?, "Done으로 옮긴 카드는 Done에 있다"
  end

  action :reopen, card: -> { when_settled(Card.all) } do |card:|
    act { card.reopen }
    assert Card.find(card.id).open?, "다시 연 카드는 열려 있다"
  end

  # 이미 Not Now에 있는 카드를 다시 Not Now로 보내는 경우는 card_postpone_proof.rb에서 따로 묻는다.
  action :postpone, card: -> { when_settled(Card.where.missing(:not_now)) } do |card:|
    act { card.postpone }
    assert Card.find(card.id).postponed?, "Not Now로 옮긴 카드는 Not Now에 있다"
  end

  action :triage, card: -> { when_settled(Card.all) }, column: ->(card:) { card.board.columns.to_a } do |card:, column:|
    act { card.triage_into(column) }
    now = Card.find(card.id)
    assert now.triaged? && now.column == column, "칸으로 옮긴 카드는 그 칸에 있다"
  end

  action :send_back, card: -> { when_settled(Card.all) } do |card:|
    act { card.send_back_to_triage }
    assert Card.find(card.id).awaiting_triage?, "Maybe?로 돌려보낸 카드는 Maybe?에 있다"
  end

  action :move, card: -> { when_settled(Card.all) }, board: ->(card:) { Board.where.not(id: card.board_id).to_a } do |card:, board:|
    act { card.move_to(board) }
    assert_equal board, Card.find(card.id).board
  end

  bound "행동은 두 번까지, 둘째가 남긴 작업은 그대로" do
    @acted < 2 || (@acted == 2 && pending_jobs.size == @left)
  end

  always "카드는 Done과 Not Now에 동시에 있지 않다" do
    Card.joins(:closure, :not_now).none?
  end

  always "Not Now에 있는 카드는 어느 칸에도 놓여 있지 않다" do
    Card.joins(:not_now).where.not(column_id: nil).none?
  end

  always "카드가 놓인 칸은 그 카드의 보드에 있는 칸이다" do
    Card.joins(:column).where("columns.board_id <> cards.board_id").none?
  end

  always "카드와 댓글의 활동 기록은 언제나 그 카드가 지금 있는 보드의 것이다" do
    Event.all.all? { |event| event.board_id == event.card.board_id }
  end

  sometimes("카드가 Done에 있다") { Card.closed.exists? }
  sometimes("카드가 Not Now에 있다") { Card.postponed.exists? }
  sometimes("카드가 칸에 놓여 있다") { Card.triaged.exists? }
  sometimes("카드가 다른 보드로 옮겨 간다") { Card.joins(:board).where(boards: { name: "Away" }).exists? }

  private
    def act(&block)
      acting_as(@owner, &block)
      @acted += 1
      @left = pending_jobs.size if @acted == 2
    end
end
