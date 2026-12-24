# 글은 그 글의 낱말로 찾아져야 하고, 지금 그 낱말이 없는 글은 찾아지지 않아야 한다. 색인(fts5)은 앱의 코드가 고친다.
class PageIndexProof < Proven::Proof
  WORDS = %w[alpha beta].freeze

  action(:write, body: WORDS) { |body:| Page.create!(body: body) }
  action(:edit, page: Page, body: WORDS) { |page:, body:| page.update!(body: body) }
  action(:erase, page: Page) { |page:| page.destroy! }
  action(:tidy) { Page.tidy }

  bound("글은 둘까지 쓴다") { Page.maximum(:id).to_i <= 2 }

  always("검색은 지금 그 낱말이 든 글을 빠짐없이, 그런 글만 찾는다") do
    WORDS.all? { |word| Page.search(word).pluck(:id).sort == Page.where(body: word).pluck(:id).sort }
  end
  sometimes("두 글이 서로 다른 낱말로 찾아진다") { Page.search("alpha").one? && Page.search("beta").one? }
end
