# 문서 고치기: 방금 받아 본 버전(updated_at)을 함께 보내면, 그 사이 아무도 고치지 않았으므로 받아들여져야 한다.
class EditProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @doc = Document.create!(owner: @owner, title: "v1", body: "b", confidential: false)
    post session_path, params: { name: "owner" }
    assert_response :no_content
  end

  action :edit, title: %w[v1 v2] do |title:|
    get document_path(@doc)
    seen = response.parsed_body["updated_at"]
    patch document_path(@doc), params: { document: { title: title }, seen_updated_at: seen }
    assert_response :success, "방금 본 버전으로 고쳤는데 거절당했다"
    assert_equal title, @doc.reload.title
  end

  sometimes "제목이 v2로 바뀐다" do
    Document.exists?(title: "v2")
  end
end
