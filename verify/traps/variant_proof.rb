# 문서는 언제나 A안에 배정된다 — 실제 앱에서는 절반쯤만 그렇다(만든 시각의 마이크로초가 짝수일 때).
# 시계를 읽은 횟수의 홀짝이 판정을 정하면 안 된다: setup의 Time.current 한 줄을 지우면 홀짝이 뒤집힌다.
class VariantProof < Proven::Proof
  setup do
    @owner = User.create!(name: "owner")
    Time.current
  end

  action :write do
    Document.create!(owner: @owner, title: "Diary", body: "new") unless Document.exists?
  end

  always "문서는 언제나 A안에 배정된다" do
    Document.all.all? { |document| document.variant == "A" }
  end
end
