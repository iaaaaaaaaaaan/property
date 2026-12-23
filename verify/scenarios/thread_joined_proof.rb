# 행동이 스레드를 띄우고, 그 스레드가 끝나기를 기다린다(join). 일은 블록 안에서 끝나지만,
# Proven 은 "늘 블록 안에서 끝난다"는 것을 확인할 방법이 없다. 스레드를 쓰는 세계는 판정하지 않는다.
class ThreadJoinedProof < Proven::Proof
  setup { User.create!(name: "a") }

  action :rename do
    Thread.new { User.first.update!(name: "b") }.join
  end

  always("사용자는 한 명이다") { User.count == 1 }
end
