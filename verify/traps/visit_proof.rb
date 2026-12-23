# 표본으로 뽑힌 방문은 없다 - 는 거짓이다: 천 건에 한 건은 표본으로 뽑힌다. 뽑는 것은 데이터베이스다(열의 기본값이 random()을 부른다).
class VisitProof < Proven::Proof
  action(:visit) { Visit.create!(path: "/") }

  bound("방문은 3번까지") { Visit.count <= 3 }

  always("표본으로 뽑힌 방문은 없다") { Visit.where(sampled: true).none? }
end
