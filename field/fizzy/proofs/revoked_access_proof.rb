require_relative "fizzy_world"

# 보드에서 내보낸 사람에게는 그 보드의 흔적이 남지 않는다: 알림, 담당, 지켜보기, 핀. 치우는 일은 나중에 도는 작업
# (Board::CleanInaccessibleDataJob)이 하고, 알림을 만드는 일도 나중에 도는 작업(NotifyRecipientsJob)이 한다. 어느 쪽이 먼저 돌지는
# 정해져 있지 않다: 치운 뒤에 알림이 만들어지면, 못 보는 카드의 제목이 알림으로 새고 다시 치워 줄 작업도 없다.
class RevokedAccessProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 900

  setup do
    account, @owner = create_account
    @mia = create_user(account, "Mia")
    quietly do
      Current.set(account: account, user: @owner) do
        board = Board.create!(name: "Home", creator: @owner)
        give_access(board, @mia)
        create_card(board, "Card", creator: @owner)
      end
    end
  end

  # 담당자로 고를 수 있는 사람은 보드의 사람뿐이다(Cards::AssignmentsController와 같은 조건).
  action :assign, card: Card, user: ->(card:) { card.board.users.active.where.not(id: @owner.id).to_a } do |card:, user:|
    acting_as(@owner) { card.toggle_assignment(user) }
  end

  action :pin, card: -> { @mia.accessible_cards.to_a } do |card:|
    acting_as(@mia) { card.pin_by(@mia) }
  end

  action :revoke, board: Board do |board:|
    acting_as(@owner) { board.accesses.revoke_from(@mia) }
  end

  bound "활동 기록은 1건까지" do
    Event.count <= 1
  end

  always "치우는 작업이 끝났으면, 접근할 수 없는 보드의 알림·담당·지켜보기·핀이 남아 있지 않다" do
    pending_jobs.include?("Board::CleanInaccessibleDataJob") || leftovers.empty?
  end

  sometimes("Mia가 담당 알림을 받는다") { Notification.where(user: @mia).exists? }
  sometimes("알림 작업이 기다리는 동안 권한이 사라지고 치우는 작업이 먼저 끝난다") do
    Access.where(user: @mia).none? && pending_jobs.include?("NotifyRecipientsJob") && !pending_jobs.include?("Board::CleanInaccessibleDataJob")
  end

  private
    def leftovers
      [ Notification, Watch, Pin ].flat_map { |model| model.where(user: @mia).to_a }.concat(Assignment.where(assignee: @mia).to_a)
        .reject { |record| Access.exists?(user_id: @mia.id, board_id: record.card.board_id) }
    end
end
