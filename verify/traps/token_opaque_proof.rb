# 링크의 토큰은 실행할 때마다 새로 뽑는다(has_secure_token). 토큰은 '매번 새롭고 서로 다른 값'일 뿐이라고 적고(opaque_tokens) 확인한다.
class TokenOpaqueProof < Proven::Proof
  opaque_tokens

  action(:share) { ShareLink.create! }
  action(:open, token: -> { ShareLink.pluck(:token) }) { |token:| ShareLink.open!(token) }

  bound("링크는 2개까지") { ShareLink.count <= 2 }

  always("링크는 한 번만 열린다") { ShareLink.where("uses > 1").none? }
  sometimes("열린 링크가 있다") { ShareLink.where(uses: 1).any? }
end
