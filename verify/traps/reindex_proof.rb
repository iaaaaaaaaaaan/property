# article_proof.rb와 같은 앱. 글 하나를 내고, 같은 것을 다시 색인에 적는 단추만 누른다: 상태가 몇 개뿐인 세계다.
# (알림의 시각이 실제 시계의 것이면 누를 때마다 새 상태가 되어 세계가 닫히지 않는다.)
class ReindexProof < Proven::Proof
  setup { Article.publish!("a") }

  action(:reindex) { Article.first.announce! }

  always "글은 하나다" do
    Article.count == 1 && IndexEntry.count == 1
  end

  budget states: 300
end
