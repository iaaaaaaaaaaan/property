# 함정 앱: 심은 버그 "문서 보기에서 권한 검사를 빠뜨림".
# Rails 통합 테스트를 쓰듯이 setup 에서 로그인해 두고, 행동에서 요청을 보낸다.
# setup 의 로그인(쿠키)이 행동으로 이어지지 않으면 이 버그는 보이지 않는다.
class LoginInSetupProof < Proven::Proof
  setup do
    owner = User.create!(name: "owner")
    User.create!(name: "stranger")
    Document.create!(owner: owner, title: "Diary", body: "secret", confidential: true)

    post session_path, params: { name: "stranger" } # 낯선 사람으로 로그인
    assert_response :no_content
  end

  action :read, document: Document do |document:|
    get document_path(document)
    refute_equal 200, response.status, "비공개 문서가 낯선 사람에게 보였다" if document.confidential?
  end

  action :publish, document: Document do |document:|
    document.update!(confidential: false)
  end
end
