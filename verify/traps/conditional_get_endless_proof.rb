# conditional_get_proof.rb 와 같지만 범위가 없다. 문서를 고칠 때마다 ETag가 전에 없던 값이 되므로 세계가
# 닫히지 않는다. 한도에서 멈추고, 무엇이 계속 새 값을 갖는지 알려 준다.
class ConditionalGetEndlessProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @doc = Document.create!(owner: @owner, title: "v1", body: "b", confidential: false)
    post session_path, params: { name: "owner" }
    assert_response :no_content
    @etag = nil
    @cached_title = nil
  end

  action :fetch do
    get document_path(@doc), headers: @etag ? { "If-None-Match" => @etag } : {}
    if response.status == 304
      assert_equal @doc.reload.title, @cached_title, "304 Not Modified를 받았는데 브라우저의 사본이 낡았다"
    else
      assert_response :success
      @etag = response.headers["ETag"]
      @cached_title = response.parsed_body["title"]
    end
  end

  action :rename, title: %w[v1 v2] do |title:|
    patch document_path(@doc), params: { document: { title: title } }
    assert_response :success
  end
end
