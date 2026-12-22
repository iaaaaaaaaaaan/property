class WaitTraceProof < Proven::Proof
  clock Time.utc(2027, 1, 31)
  setup { User.create!(name: "alice") }
  action(:wait) { travel 1.day }
  always("아직 1월이다") { Time.current.month == 1 }
end
