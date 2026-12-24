# 사용자에게는 이름이 있다 - 캐시와 상관없는 성질이다.
# 이 앱은 환영 보너스를 줬는지를 Rails.cache가 아니라 제가 따로 만든 저장소(MemoryStore)에 적어 둔다. test 환경의 Rails.cache는 null_store 그대로다.
class OwnCacheProof < Proven::Proof
  setup do
    User.create!(name: "alice", points: 8)
  end

  action :claim, user: User do |user:|
    user.claim_welcome_bonus!
  end

  always "사용자에게는 이름이 있다" do
    User.where(name: [nil, ""]).none?
  end
end
