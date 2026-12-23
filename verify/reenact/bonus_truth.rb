# Proven 없이, 빈 테스트 DB와 빈 캐시에서: 8점인 alice가 환영 보너스(5점)를 받는다. 10점을 넘는가.
require_relative "support"

Reenact.empty!(User)
Rails.cache.clear
alice = User.create!(name: "alice", points: 8)
alice.claim_welcome_bonus!
Reenact.done(User.where("points > 10").exists?)
