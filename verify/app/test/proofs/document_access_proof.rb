# 문서 접근 권한: 실제 HTTP 요청으로, 누가 무엇을 보고 고칠 수 있는지 확인한다.
class DocumentAccessProof < Proven::Proof
  setup do
    owner = User.create!(name: "owner")
    User.create!(name: "stranger")
    User.create!(name: "admin", admin: true)
    Document.create!(owner: owner, title: "Diary", body: "secret", confidential: true)
    Document.create!(owner: owner, title: "Flyer", body: "hello", confidential: false)
  end

  action :read, reader: User, document: Document do |reader:, document:|
    sign_in reader
    get document_path(document)

    if may_read?(reader, document)
      assert_response :success
      assert_equal document.title, response.parsed_body["title"]
    else
      assert_response :not_found
    end
  end

  action :list, reader: User do |reader:|
    sign_in reader
    get documents_path

    assert_response :success
    expected = Document.order(:id).select { |document| may_read?(reader, document) }.map(&:title)
    assert_equal expected, response.parsed_body.map { |document| document["title"] }
  end

  action :set_confidential, editor: User, document: Document, confidential: [ true, false ] do |editor:, document:, confidential:|
    sign_in editor
    patch document_path(document), params: { document: { confidential: confidential } }

    if editor.admin? || editor == document.owner
      assert_response :success
      assert_equal confidential, document.reload.confidential
    else
      assert_includes [ 403, 404 ], response.status
      assert_equal document.confidential, document.reload.confidential
    end
  end

  always "문서의 주인은 바뀌지 않는다" do
    Document.where.not(owner: User.find_by!(name: "owner")).none?
  end

  sometimes "비공개 문서가 공개로 바뀔 수 있다" do
    Document.where(confidential: true).none?
  end

  private
    # 이 증명이 주장하는 규칙. 앱의 구현(Document#visible_to?)을 부르지 않고 따로 적는다.
    def may_read?(user, document)
      user.admin? || user == document.owner || !document.confidential?
    end

    def sign_in(user)
      post session_path, params: { name: user.name }
      assert_response :no_content
    end
end
