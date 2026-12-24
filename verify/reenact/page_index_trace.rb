# Proven이 찾은 반례의 걸음을, Proven 없이 실제 앱에서 그대로 밟는다.
require_relative "support"

Reenact.empty!(Page)
Reenact.recipe.each do |step|
  args = step.fetch("args")
  case step.fetch("action")
  when "write" then Page.create!(body: args.fetch("body"))
  when "edit" then Page.find(args.fetch("page").fetch("id")).update!(body: args.fetch("body"))
  when "erase" then Page.find(args.fetch("page").fetch("id")).destroy!
  when "tidy" then Page.tidy
  else abort "모르는 행동: #{step["action"]}"
  end
end
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "검색은 지금 그 낱말이 든 글을 빠짐없이, 그런 글만 찾는다"
Reenact.done(%w[alpha beta].any? { |word| Page.search(word).pluck(:id).sort != Page.where(body: word).pluck(:id).sort })
