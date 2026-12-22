# open_session 으로 연 두 번째 브라우저를 인스턴스 변수에 담아 다음 블록으로 넘기려 한다.
class SecondBrowserProof < Proven::Proof
  setup do
    User.create!(name: "owner")
    @other = open_session
  end

  action(:visit) { @other.get documents_path }

  always("사용자가 있다") { User.exists? }
end
