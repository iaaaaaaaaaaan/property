# 확인 블록이 시계를 움직인다. 확인 블록은 세계를 바꾸면 안 된다.
class ClockInCheckProof < Proven::Proof
  setup do
    User.create!(name: "alice")
  end

  always "사용자가 있다" do
    travel 1.day
    User.exists?
  end
end
