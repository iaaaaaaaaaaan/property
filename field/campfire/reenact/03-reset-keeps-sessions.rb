# 심은 버그 03: 세션을 끊는 것이 현재 비밀번호를 물었을 때(프로필 화면)로 좁혀짐. 재설정 링크로 비밀번호를 바꿔도 훔친 세션이 살아 있다.
require_relative "support"
R = Reenact

R.scene("남이 로그인해 있는 동안 주인이 재설정 링크로 비밀번호를 바꾼다") do
  R.account
  jz = R.user("jz")
  link = jz.password_reset_token
  thief = R.browser(jz)
  before = thief.tap { |b| b.get "/users/me/profile" }.response.status

  owner = R.browser
  owner.patch "/session/password_resets/#{link}", params: { password: "brand-new-secret" }
  after = thief.tap { |b| b.get "/users/me/profile" }.response.status
  puts "        재설정 응답 #{owner.response.status}; 남의 브라우저: 전 #{before} → 뒤 #{after}; 남은 세션 #{jz.sessions.count}개"
  ("비밀번호를 바꾼 뒤에도 전에 열린 세션이 #{after}을 받는다" if after == 200)
end

R.scene("프로필에서 바꾸면 끊긴다(버그가 있어도 멀쩡한 길)") do
  R.account
  jz = R.user("jz")
  thief, owner = R.browser(jz), R.browser(jz)
  owner.patch "/users/me/profile", params: { user: { password: "brand-new-secret", password_challenge: R::PASSWORD } }
  after = thief.tap { |b| b.get "/users/me/profile" }.response.status
  ("전에 열린 세션이 #{after}을 받는다" if after == 200)
end
R.finish
