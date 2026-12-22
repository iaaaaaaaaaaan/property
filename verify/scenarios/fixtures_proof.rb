# 테스트에서 옮겨 온 fixtures 선언. 증명의 세계는 빈 데이터베이스에서 시작한다: 무엇을 하라는지 알려야 한다.
class FixturesProof < Proven::Proof
  fixtures :users

  always("사용자가 있다") { User.exists? }
end
