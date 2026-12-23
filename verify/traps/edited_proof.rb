# 고친 문서에는 "수정됨" 표시가 붙는다(updated_at이 created_at보다 나중이면 고친 것).
class EditedProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @doc = Document.create!(owner: @owner, title: "v1", body: "b", confidential: false)
    post session_path, params: { name: "owner" }
    assert_response :no_content
  end

  action :look do
    get document_path(@doc)
    assert_equal @doc.reload.title != "v1", response.parsed_body["edited"], "수정됨 표시가 실제와 다르다"
  end

  action :rename, title: %w[v2 v3] do |title:|
    next if @doc.title == title

    patch document_path(@doc), params: { document: { title: title } }
    assert_response :success
    get document_path(@doc)
    assert response.parsed_body["edited"], "제목을 고쳤는데 수정됨 표시가 없다"
  end
end
