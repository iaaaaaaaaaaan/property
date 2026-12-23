# 포인트는 10점을 넘지 않는다.
# 이 앱은 환영 보너스를 줬는지를 캐시(파일 저장소)에 물어본다(Rails.cache.exist?). 캐시 파일은 프로세스가 끝나도 남는다.
class BonusProof < Proven::Proof
  setup do
    User.create!(name: "alice", points: 8)
  end

  action :claim, user: User do |user:|
    user.claim_welcome_bonus!
  end

  always "포인트는 10점을 넘지 않는다" do
    User.where("points > 10").none?
  end
end
