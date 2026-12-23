# 조건부 GET: 브라우저가 가진 사본이 낡았으면 서버는 304가 아니라 새 내용을 줘야 한다.
# ETag는 문서를 고친 시각에서 나오고, 고칠 때마다 전에 없던 값이 된다. 그래서 고치는 횟수에 범위를 둔다
# (범위가 없으면 세계가 닫히지 않는다: conditional_get_endless_proof.rb).
class ConditionalGetProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @doc = Document.create!(owner: @owner, title: "v1", body: "b", confidential: false)
    post session_path, params: { name: "owner" }
    assert_response :no_content
    @etag = nil          # 브라우저가 기억해 둔 ETag
    @cached_title = nil  # 브라우저가 가진 사본
    @not_modified = false
    @renames = 0
  end

  action :fetch do
    get document_path(@doc), headers: @etag ? { "If-None-Match" => @etag } : {}
    if response.status == 304
      assert_equal @doc.reload.title, @cached_title, "304 Not Modified를 받았는데 브라우저의 사본이 낡았다"
      @not_modified = true
    else
      assert_response :success
      @etag = response.headers["ETag"]
      @cached_title = response.parsed_body["title"]
    end
  end

  action :rename, title: %w[v1 v2] do |title:|
    patch document_path(@doc), params: { document: { title: title } }
    assert_response :success
    @renames += 1
  end

  bound "고치기는 2번까지" do
    @renames <= 2
  end

  sometimes "브라우저가 304를 받는다" do
    @not_modified
  end
end
