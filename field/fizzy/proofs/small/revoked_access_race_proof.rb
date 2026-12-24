require_relative "../fizzy_world"

# 보드에서 내보낸 사람에게는 그 보드의 흔적이 남지 않는다: 알림, 담당, 지켜보기, 핀. 치우는 일은 나중에 도는 작업
# (Board::CleanInaccessibleDataJob)이 하고, 알림을 만드는 일도 나중에 도는 작업(NotifyRecipientsJob)이 한다. 어느 쪽이 먼저 돌지는
# 정해져 있지 않다: 치운 뒤에 알림이 만들어지면, 못 보는 카드의 제목이 알림으로 새고 다시 치워 줄 작업도 없다.
# 작은 세계: 담당을 한 번 맡기고 한 번 내보낸다. 핀은 없다. 알림이 치워진 뒤에 푸시 작업이 아직 기다리는 상태는 범위 밖이다: 거기서 푸시 작업은
# 예외로 끝나고(원래 앱의 결함, reenact/10), 그런 세계에서 Proven은 판정하지 않는다. 그러니 "알림 → 치우기 → 푸시"의 순서에 대해서는 아무 말도 하지 않는다.
# 그 세계도 상태 2만 개를 넘어서, 이 파일은 도는 작업을 더 줄인다: 담당을 맡긴 뒤의 웹훅·활동 급증·멘션 작업은 큐에 남아 있기만 하고 돌지 않는다.
# 그 작업들이 이 성질에 끼어드는 경우에 대해서는 아무 말도 하지 않는다. 알림 작업과 치우는 작업은 모든 순서로 돈다.
class RevokedAccessRaceProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 1500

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

  action :revoke, board: -> { @mia.boards.to_a } do |board:|
    acting_as(@owner) { board.accesses.revoke_from(@mia) }
  end

  bound "활동 기록은 1건까지" do
    Event.count <= 1
  end

  bound "치워진 알림의 푸시 작업이 기다리지 않는 동안" do
    !(pending_jobs.include?("Notification::PushJob") && Notification.none?)
  end

  bound "웹훅·활동 급증·멘션 작업이 돌지 않는 동안" do
    Event.none? || (%w[ Event::WebhookDispatchJob Card::ActivitySpike::DetectionJob Mention::CreateJob ] - pending_jobs).empty?
  end

  always "치우는 작업이 끝났으면, 접근할 수 없는 보드의 알림·담당·지켜보기·핀이 남아 있지 않다" do
    pending_jobs.include?("Board::CleanInaccessibleDataJob") || leftovers.empty?
  end

  sometimes("Mia가 담당 알림을 받는다") { Notification.where(user: @mia).exists? }
  sometimes("알림 작업이 기다리는 동안 권한이 사라지고 치우는 작업이 먼저 끝난다") do
    Access.where(user: @mia).none? && pending_jobs.include?("NotifyRecipientsJob") && !pending_jobs.include?("Board::CleanInaccessibleDataJob")
  end

  sometimes("알림이 만들어졌다가, 권한이 사라진 뒤 치워진다") do
    Notification.none? && Access.where(user: @mia).none? && Event.exists? && (pending_jobs & %w[ NotifyRecipientsJob Board::CleanInaccessibleDataJob ]).empty?
  end

  private
    def leftovers
      [ Notification, Watch, Pin ].flat_map { |model| model.where(user: @mia).to_a }.concat(Assignment.where(assignee: @mia).to_a)
        .reject { |record| Access.exists?(user_id: @mia.id, board_id: record.card.board_id) }
    end
end
