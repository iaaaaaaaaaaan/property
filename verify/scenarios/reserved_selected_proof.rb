# @selected 는 Rails 의 assert_select 가 블록 안에서 잠깐 쓰는 이름이다. 증명이 이 이름에 값을 담으면
# 다음 블록에는 전달되지 않는다. 말없이 잃어버리지 말고 알려야 한다.
class ReservedSelectedProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    @selected = nil
  end

  action(:pick, user: User) { |user:| @selected = user }

  always("고른 사람이 있으면 그 사람은 owner다") { @selected.nil? || @selected == @owner }
end

# with_routing 이 쓰는 이름(@routes)도 마찬가지다.
class ReservedRoutesProof < Proven::Proof
  setup { @routes = ["/a", "/b"] }

  always("경로가 두 개 있다") { @routes&.size == 2 }
end
