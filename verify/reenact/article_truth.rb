# Proven 없이, 빈 테스트 DB에서, 실제 시계로: 글을 내는 일을 처음부터 100번, 될 수 있는 대로 빨리 해 본다.
# 낸 글은 언제나 검색에 반영되어 있어야 한다. 다시 색인에 적는 단추를 눌러도 글과 색인은 하나씩이어야 한다.
require_relative "support"

Reenact.empty!(Article, IndexEntry)
stale = 100.times.any? do
  IndexEntry.delete_all
  Article.delete_all
  Article.publish!("a")
  !Article.all.all?(&:searchable?)
end
3.times { Article.first.announce! }
Reenact.done(stale || Article.count != 1 || IndexEntry.count != 1)
