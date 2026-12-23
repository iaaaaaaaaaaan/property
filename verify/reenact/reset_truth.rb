# Proven 없이, 빈 테스트 DB에서: 비밀번호 재설정 링크를 받고, 그 링크로 바꾼 뒤, 같은 링크를 다시 써 본다. 다시 쓸 수 없어야 한다.
require_relative "support"

Reenact.empty!(Member)
member = Member.create!(email: "a@example.com", password_mark: "old")
token = member.generate_token_for(:password_reset)
sleep 0.01
abort "링크로 바꾸지 못했습니다" unless Member.reset!(token, "new")
Reenact.done(!Member.find_by_token_for(:password_reset, token).nil?)
