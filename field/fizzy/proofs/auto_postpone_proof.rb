require_relative "fizzy_world"

# 자동으로 미루기: 매시간 도는 청소(Card.auto_postpone_all_due)는 보드가 정한 기간(없으면 계정의 기본값 30일) 동안 아무 일도 없던 카드만,
# 그리고 그런 카드는 모두 Not Now로 보낸다. 기간을 잘못 고르면 일하던 카드가 보드에서 조용히 사라진다.
class AutoPostponeProof < Proven::Proof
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
        slow = Board.create!(name: "Slow", creator: @owner)
        [ fast, slow ].each { |board| create_card(board, "In #{board.name}", creator: @owner) }
      end
    end
    @days = 0
  end

  action :wait, days: [ 2, 28 ] do |days:|
    travel days.days
    @days += days
  end

  action :sweep, now: -> { pending_jobs.any? ? [] : [ true ] } do |now:|
    before = Card.all.map { |card| [ card.title, card.not_now.present? ] }.to_h
    due = Card.all.reject(&:not_now).select { |card| card.last_active_at <= Time.current - DAYS.fetch(card.board.name).days }.map(&:title)
    quietly { Card.auto_postpone_all_due }
    after = Card.all.map { |card| [ card.title, card.not_now.present? ] }.to_h
    assert_equal before.merge(due.index_with(true)), after, "기간이 지난 카드만, 모두 Not Now로 간다"
  end

  action :bring_back, card: -> { when_settled(Card.joins(:not_now)) } do |card:|
    acting_as(@owner) { card.send_back_to_triage }
  end

  bound("34일까지") { @days <= 34 }
  bound("활동 기록은 3건까지") { Event.count <= 3 }

  every_step "카드가 미뤄지면 그 카드에 자동으로 미뤘다는 기록이 남는다", watch: -> { [ Card::NotNow.pluck(:card_id), Event.where(action: "card_auto_postponed").pluck(:eventable_id) ] } do |was, now|
    (now[0] - was[0]).all? { |card_id| now[1].count(card_id) == was[1].count(card_id) + 1 }
  end

  sometimes("빠른 보드의 카드만 미뤄져 있다") { Card.joins(:not_now).pluck(:title) == [ "In Fast" ] }
  sometimes("느린 보드의 카드도 미뤄진다") { Card.joins(:not_now).exists?(title: "In Slow") }
end
