# Proven 없이: 글을 둘 쓰고, 첫 글을 다른 낱말로 고쳐 쓴다. 검색이 지금 그 낱말이 든 글과 다른 것을 찾는가?
require_relative "support"

Reenact.empty!(Page)
page = Page.create!(body: "alpha")
Page.create!(body: "beta")
page.update!(body: "beta")
Reenact.done(%w[alpha beta].any? { |word| Page.search(word).pluck(:id).sort != Page.where(body: word).pluck(:id).sort })
