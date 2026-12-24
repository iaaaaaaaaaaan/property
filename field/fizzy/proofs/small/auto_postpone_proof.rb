require_relative "../fizzy_world"

# 자동으로 미루기: 매시간 도는 청소(Card.auto_postpone_all_due)는 보드가 정한 기간(없으면 계정의 기본값 30일) 동안 아무 일도 없던 카드만,
# 그리고 그런 카드는 모두 Not Now로 보낸다. 기간을 잘못 고르면 일하던 카드가 보드에서 조용히 사라진다.
# 작은 세계: 카드가 하나다(어느 보드에 놓일지는 첫 걸음이 고른다. 두 보드는 언제나 다 있다). 기다리기는 두 번까지(2, 4, 28, 30, 56일),
# 미뤄진 카드를 되돌리는 일은 없다. 한 번의 청소가 카드 여러 장을 미루는 경우는 보지 않는다.
class AutoPostponeSmallProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 900
  clock Time.utc(2027, 1, 4, 9)

  DAYS = { "Fast" => 3, "Slow" => 30 }.freeze

  setup do
    account, @owner = create_account
    quietly do
      Current.set(account: account, user: @owner) do
        fast = Board.create!(name: "Fast", creator: @owner)
        fast.update!(auto_postpone_period: 3.days)
        Board.create!(name: "Slow", creator: @owner)
      end
    end
    @waits = 0
  end

  # 보드를 이름으로 고른다. 레코드로 고르면 h12까지는 Proven의 결함 때문에 모름이었다(logs/engine-issues/02). h13에서 고쳐졌고, 레코드로 고르는 것은 _by_record_proof.rb다.
  action :place, board: -> { Card.none? && @waits.zero? ? DAYS.keys : [] } do |board:|
    acting_as(@owner) { create_card(Board.find_by!(name: board), "In #{board}", creator: @owner) }
  end

  action :wait, days: [ 2, 28 ] do |days:|
    travel days.days
    @waits += 1
  end

  action :sweep, now: -> { pending_jobs.any? ? [] : [ true ] } do |now:|
    before = Card.all.map { |card| [ card.title, card.not_now.present? ] }.to_h
    due = Card.all.reject(&:not_now).select { |card| card.last_active_at <= Time.current - DAYS.fetch(card.board.name).days }.map(&:title)
    quietly { Card.auto_postpone_all_due }
    after = Card.all.map { |card| [ card.title, card.not_now.present? ] }.to_h
    assert_equal before.merge(due.index_with(true)), after, "기간이 지난 카드만, 모두 Not Now로 간다"
  end

  bound("기다리기는 두 번까지") { @waits <= 2 }

  every_step "카드가 미뤄지면 그 카드에 자동으로 미뤘다는 기록이 남는다", watch: -> { [ Card::NotNow.pluck(:card_id), Event.where(action: "card_auto_postponed").pluck(:eventable_id) ] } do |was, now|
    (now[0] - was[0]).all? { |card_id| now[1].count(card_id) == was[1].count(card_id) + 1 }
  end

  sometimes("빠른 보드의 카드가 미뤄진다") { Card.joins(:not_now).pluck(:title) == [ "In Fast" ] }
  sometimes("느린 보드의 카드도 미뤄진다") { Card.joins(:not_now).exists?(title: "In Slow") }
end
