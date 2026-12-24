require_relative "fizzy_world"

# 비공개 보드: 접근 권한(accesses 행)이 있는 사람만 카드를 보고 고친다. 권한을 잃거나 카드가 다른 보드로 옮겨 가면, 바로 다음 요청부터 못 본다.
# 모든 행동은 실제 HTTP 요청(JSON API)이다.
class BoardAccessProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 900

  setup do
    @account, @owner = create_account
    @mia = create_user(@account, "Mia")
    quietly do
      Current.set(account: @account, user: @owner) do
        home = Board.create!(name: "Home", creator: @owner)
        Board.create!(name: "Secret", creator: @owner)
        give_access(home, @mia)
        create_card(home, "Card", creator: @owner)
      end
    end
    @tokens = { @owner.name => api_token(@owner), @mia.name => api_token(@mia) }
  end

  action :read, reader: %w[Olive Mia], card: Card do |reader:, card:|
    status = api(:get, "/cards/#{card.number}", token: @tokens[reader], account: @account)
    if may_see?(reader, card)
      assert_equal 200, status
      assert_equal card.title, response.parsed_body["title"]
    else
      assert_equal 404, status
    end
  end

  action :rename, editor: %w[Olive Mia], card: Card do |editor:, card:|
    status = api(:patch, "/cards/#{card.number}", token: @tokens[editor], account: @account, params: { card: { title: "By #{editor}" } })
    if may_see?(editor, card)
      assert_equal 200, status
      assert_equal "By #{editor}", Card.find(card.id).title
    else
      assert_equal 404, status
      assert_equal card.title, Card.find(card.id).title
    end
  end

  action :revoke, board: Board do |board:|
    acting_as(@owner) { board.accesses.revoke_from(@mia) }
  end

  action :move, card: Card, board: ->(card:) { Board.where.not(id: card.board_id).to_a } do |card:, board:|
    acting_as(@owner) { card.move_to(board) }
  end

  bound "활동 기록은 1건까지" do
    Event.count <= 1
  end

  always "Mia의 카드 목록에는 볼 수 있는 카드만, 빠짐없이 나온다" do
    api(:get, "/cards", token: @tokens["Mia"], account: @account)
    response.status == 200 &&
      response.parsed_body.map { |card| card["title"] }.sort == Card.all.select { |card| may_see?("Mia", card) }.map(&:title).sort
  end

  sometimes("Mia가 권한을 잃는다") { Access.where(user: @mia).none? }
  sometimes("카드가 Mia가 못 보는 보드로 옮겨 간다") { Access.where(user: @mia).exists? && Card.joins(:board).where(boards: { name: "Secret" }).exists? }
  sometimes("Mia가 카드를 고친다") { Card.exists?(title: "By Mia") }

  private
    # 이 증명이 주장하는 규칙. 앱의 accessible_cards나 accessible_to?를 부르지 않고 따로 적는다.
    def may_see?(name, card)
      Access.exists?(user_id: User.find_by!(name: name).id, board_id: card.board_id)
    end
end
