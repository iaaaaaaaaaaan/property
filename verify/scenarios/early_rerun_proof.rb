# 실행할 때마다 다른 값(걸린 시간)을 행에 적는 행동. 이런 세계는 닫히지 않는다.
# 한도에 닿을 때까지 기다리게 하지 않고, 같은 걸음을 그 자리에서 한 번 더 해 보고 곧바로 알려야 한다.
class EarlyRerunProof < Proven::Proof
  setup do
    Document.create!(owner: User.create!(name: "owner"), title: "Diary", body: "")
  end

  action :measure, document: Document do |document:|
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    document.touch
    document.update!(body: "took #{Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - started}ns")
  end

  always "문서는 하나다" do
    Document.count == 1
  end
end
