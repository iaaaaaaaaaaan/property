# Proven 없이: 방문을 기록하는 한 걸음을, 표본으로 뽑힌 것이 나올 때까지(많아야 30000번) 해 본다.
require_relative "support"

Reenact.empty!(Visit)
30.times do
  Visit.transaction { 1000.times { Visit.create!(path: "/") } }
  break if Visit.where(sampled: true).exists?
end
Reenact.done(Visit.where(sampled: true).exists?)
