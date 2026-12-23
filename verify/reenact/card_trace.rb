# Proven이 찾은 반례의 걸음(edit)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 보고서가 말한 대로 걸음마다 그 앞에서 그만큼(1밀리초 남짓)만 기다린다.
require_relative "support"

Reenact.empty!(Card)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "고친 카드는 지켜보는 사람에게 알려져 있다"
abort "걸음 앞에 시간을 두고 찾은 반례가 아닙니다" unless Reenact.trace["pauses"]
abort "걸음 사이가 1초가 안 될 때의 반례라는 말이 보고서에 없습니다" unless Reenact.trace["apart"] == false
Card.create!(title: "a")
Reenact.recipe.each do |step|
  Reenact.pause
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "edit"

  Card.first.edit!("b")
end
Reenact.done(Card.all.any? { |card| card.edited? && !card.watchers_told })
