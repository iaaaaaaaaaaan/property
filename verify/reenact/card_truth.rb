# Proven 없이, 빈 테스트 DB에서: 카드를 만들고 2밀리초 뒤에 고친다. 고친 것으로 보이는 카드는 지켜보는 사람에게 알려져 있어야 한다.
# (만들고 1초 넘게 지나서 고치면 알린다는 것도 확인한다: 이 버그는 걸음 사이가 0.5초가 안 될 때만 나타난다.)
require_relative "support"

Reenact.empty!(Card)
untold = ->(pause) do
  Card.delete_all
  card = Card.create!(title: "a")
  sleep pause
  card.edit!("b")
  card.edited? && !card.watchers_told
end
soon = untold.call(0.002)
later = untold.call(1.1)
abort "1초 넘게 지나서 고쳐도 알리지 않습니다" if later
Reenact.done(soon)
