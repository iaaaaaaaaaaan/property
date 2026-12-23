# 글을 내면 Active Support 알림을 듣는 코드가 검색 색인을 고친다. 색인에 적는 시각은 알림이 준 시각(started)이다.
# 올바른 앱이다. 알림의 시각도 Proven의 시계에서 나와야 한다: 실제 시계의 것이면 글의 시각(Proven의 시계)보다
# 앞서거나 뒤서서, 올바른 앱에 반례가 나오거나 판정이 실행할 때마다 달라진다.
class ArticleProof < Proven::Proof
  action :publish do
    Article.publish!("a")
  end

  always "낸 글은 검색에 반영되어 있다" do
    Article.all.all?(&:searchable?)
  end

  bound "글은 2건까지" do
    Article.count <= 2
  end
end
