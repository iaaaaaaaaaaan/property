# 인스턴스 변수가 가리키던 레코드가 지워지면, 그 변수는 다음 블록에서 nil 이다.
class GoneRecordProof < Proven::Proof
  setup { @token = Token.create!(label: "ci", digest: "abc") }
  action(:revoke) { @token&.destroy! }
  always("토큰이 지워지면 변수도 비어 있다") { Token.exists? ? !@token.nil? : @token.nil? }
  sometimes("토큰이 지워진다") { Token.none? }
end
