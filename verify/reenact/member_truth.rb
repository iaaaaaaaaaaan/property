# Proven 없이: 가입하고, 틀린 비밀번호로 한 번, 맞는 비밀번호로 한 번 들어온다. 방문 수가 1이 아니면 깨진 것이다.
require_relative "support"

Reenact.empty!(Member)
Member.create!(email: "kim@example.com", password: "secret")
Member.sign_in!("kim@example.com", "wrong")
Member.sign_in!("kim@example.com", "secret")
Reenact.done(Member.sum(:visits) != 1)
