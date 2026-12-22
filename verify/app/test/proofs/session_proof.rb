# 로그인: 브라우저(쿠키)는 걸음에서 걸음으로 이어진다.
# 누가 로그인해 있든, 남의 비공개 문서는 보이지 않는다.
class SessionProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @stranger = User.create!(name: "stranger")
    @diary = Document.create!(owner: @owner, title: "Diary", body: "secret", confidential: true)
    @me = nil # 지금 로그인한 사람. 앱에게 묻지 않고, 이 증명이 따로 기억해 둔다.
  end

  action :log_in, user: User do |user:|
    post session_path, params: { name: user.name }
    assert_response :no_content
    @me = user
  end

  action :log_out do
    delete session_path
    assert_response :no_content
    @me = nil
  end

  action :read do
    get document_path(@diary)

    if @me.nil?
      assert_response :unauthorized
    elsif @me == @owner
      assert_response :success
      assert_equal "secret", response.parsed_body["body"]
    else
      assert_response :not_found
    end
  end

  always "로그인한 사람만 문서 목록을 받는다" do
    get documents_path
    response.status == (@me ? 200 : 401)
  end

  sometimes "낯선 사람이 로그인해 있다" do
    @me == @stranger
  end
end
