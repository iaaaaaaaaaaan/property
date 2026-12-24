require_relative "../fizzy_world"

# 칸의 순서: 한 보드의 칸들은 저마다 다른 자리(position)를 갖고, 왼쪽·오른쪽으로 옮기면 바로 옆 칸과만 자리를 바꾼다.
# 자리가 겹치면 그 두 칸은 다시는 서로 자리를 바꿀 수 없다(position < ?, position > ? 로 옆 칸을 찾으므로).
# 작은 세계: 칸을 새로 만드는 일은 한 번뿐이다(만들고 지우기를 되풀이하면 id가 늘 새 값이라 세계가 끝나지 않는다).
# 그래서 두 번 이상 새로 만드는 경우는 보지 않는다.
class ColumnOrderSmallProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 900

  setup do
    account, @owner = create_account
    quietly do
      Current.set(account: account, user: @owner) do
        @board = Board.create!(name: "Home", creator: @owner)
        first, * = %w[ A B C ].map { |name| @board.columns.create!(name: name) }
        @added = 0
        create_card(@board, "Card", creator: @owner).update_columns(column_id: first.id)
      end
    end
  end

  action :add do
    @added += 1
    acting_as(@owner) { @board.columns.create!(name: "New") }
  end

  # 칸을 이름으로 고른다(이름은 저마다 다르다). 레코드로 고르면 h12까지는 Proven의 결함 때문에 모름이었다(logs/engine-issues/02). h13에서 고쳐졌고, 레코드로 고르는 것은 _by_record_proof.rb다.
  action :move, column: -> { names }, to: %w[ left right ] do |column:, to:|
    column = Column.find_by!(name: column)
    before = order
    acting_as(@owner) { to == "left" ? column.move_left : column.move_right }

    here = before.index(column.id)
    there = to == "left" ? here - 1 : here + 1
    expected = before.dup
    expected[here], expected[there] = expected[there], expected[here] if there.between?(0, before.size - 1)
    assert_equal expected, order, "바로 옆 칸과만 자리를 바꾼다"
  end

  action :remove, column: -> { names } do |column:|
    acting_as(@owner) { Column.find_by!(name: column).destroy }
  end

  bound("칸은 한 번만 새로 만든다") { @added <= 1 }

  always "한 보드의 칸들은 저마다 자리가 다르다" do
    Column.group(:board_id, :position).having("COUNT(*) > 1").count.empty?
  end

  always "칸이 없어져도 카드는 남고, 없는 칸을 가리키지 않는다" do
    Card.count == 1 && Card.where.not(column_id: nil).where.missing(:column).none?
  end

  sometimes("카드가 있던 칸이 없어진다") { Card.exists?(column_id: nil) }
  sometimes("칸이 하나도 없다") { Column.none? }

  private
    def names
      Column.order(:name).pluck(:name)
    end

    def order
      Column.order(:position).pluck(:id)
    end
end
