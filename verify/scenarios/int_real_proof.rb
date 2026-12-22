# binary(BLOB) 열에는 타입 변환이 없다: 정수 1 과 실수 1.0 이 서로 다른 값으로 저장된다.
class IntRealProof < Proven::Proof
  setup do
    Token.create!(label: "ci", digest: "abc")
  end

  action :stamp, value: ["1", "1.0"] do |value:|
    Token.update_all("digest = #{value}")
  end

  always "토큰은 하나다" do
    Token.count == 1
  end
end
