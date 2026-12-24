require_relative "../fizzy_world"

# "Not Now"로 보내기: 어디에 있던 카드든 보내면 거기에 있고, 한 번 보낸 일은 활동 기록에 한 번만 남는다.
# (활동 기록 하나하나가 알림과 웹훅이 되므로, 두 번 남으면 사람들이 두 번 통보받는다.)
# 작은 세계: 이미 Not Now에 있는 카드는 다시 보내지 않는다(그 반례는 card_postpone_proof.rb). 닫힌 카드를 보내는 경우만 남는다.
class CardPostponeClosedProof < Proven::Proof
  include FizzyWorld

  opaque_tokens
  budget seconds: 900

  setup do
    account, @owner = create_account
    quietly do
      Current.set(account: account, user: @owner) do
        create_card(Board.create!(name: "Home", creator: @owner), "Card", creator: @owner)
      end
    end
  end

  action :postpone, card: -> { when_settled(Card.where.missing(:not_now)) } do |card:|
    acting_as(@owner) { card.postpone }
    assert Card.find(card.id).postponed?, "Not Now로 보낸 카드는 Not Now에 있다"
  end

  action :close, card: -> { when_settled(Card.all) } do |card:|
    acting_as(@owner) { card.close }
  end

  bound "활동 기록은 4건까지" do
    Event.count <= 4
  end

  every_step "한 걸음이 같은 활동 기록을 두 번 남기지 않는다", watch: -> { Event.pluck(:id, :action).to_h } do |was, now|
    added = now.except(*was.keys).values
    added.uniq.size == added.size
  end

  sometimes("카드가 Not Now에 있다") { Card.postponed.exists? }
  sometimes("닫힌 카드가 있다") { Card.closed.exists? }
end
