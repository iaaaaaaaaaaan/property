# jotting_page_proof.rb와 같은 앱. 쓰는 걸음마다 1초가 흐른다고 적었다: id에 담긴 초가 달라서, 탐색도 쓴 순서대로 본다.
class JottingPageApartProof < Proven::Proof
  opaque_tokens

  action(:write) do
    travel 1.second
    post "/jottings"
  end

  bound("쪽지는 여섯까지") { Jotting.count <= 6 }

  always("1초씩 떨어져 쓴 한 쪽은 쓴 순서대로 보인다") { Jotting.count < 6 || Jotting.timeline.pluck(:number) == [1, 2, 3, 4, 5, 6] }
end
