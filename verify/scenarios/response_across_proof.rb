# 앞 걸음이 받은 응답을 확인 블록에서 읽으려 한다. 응답은 블록에서 블록으로 이어지지 않는다.
class ResponseAcrossProof < Proven::Proof
  setup do
    User.create!(name: "alice")
    post session_path, params: { name: "alice" }
  end

  action :list do
    get documents_path
  end

  always "마지막 응답은 성공이다" do
    response.successful?
  end
end
