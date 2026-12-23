# 공유 링크는 한 번만 열린다 - 는 거짓이다(두 번 열 수 있다). 링크의 토큰은 실행할 때마다 새로 뽑는다(has_secure_token).
class TokenProof < Proven::Proof
  action(:share) { ShareLink.create! }
  action(:open, token: -> { ShareLink.pluck(:token) }) { |token:| ShareLink.open!(token) }

  bound("링크는 1개까지") { ShareLink.count <= 1 }

  always("링크는 한 번만 열린다") { ShareLink.where("uses > 1").none? }
end
