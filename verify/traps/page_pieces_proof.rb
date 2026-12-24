# 색인이 몇 조각으로 쓰였는지는 색인에 딸린 표(page_index_data)에 있다. 그것은 색인의 내용이 아니라 색인이 만들어진 경로에 달려 있다.
class PagePiecesProof < Proven::Proof
  action(:write, body: %w[alpha beta]) { |body:| Page.create!(body: body) }

  bound("글은 둘까지 쓴다") { Page.maximum(:id).to_i <= 2 }

  always("색인은 다섯 조각을 넘지 않는다") { Page.pieces <= 5 }
end
