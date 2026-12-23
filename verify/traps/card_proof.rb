# 고친 카드는 지켜보는 사람에게 알려져 있다. 이 앱은 만든 지 0.5초 안에 고친 것은 알리지 않는데(편집기가 만든 직후에
# 한 번 더 저장하므로), 고쳤는지는 밀리초까지의 시각으로 안다. 만들고 1밀리초에서 0.5초 사이에 고치면 깨진다.
class CardProof < Proven::Proof
  setup do
    Card.create!(title: "a")
  end

  action :edit do
    Card.first.edit!("b")
  end

  always "고친 카드는 지켜보는 사람에게 알려져 있다" do
    Card.all.none? { |card| card.edited? && !card.watchers_told }
  end
end
