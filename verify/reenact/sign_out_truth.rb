# Proven 없이, 빈 테스트 DB에서: 토큰을 받고 곧바로(같은 초 안에) 모든 기기에서 로그아웃한다. 옛 토큰은 쓸 수 없어야 한다.
# (토큰을 받고 1초 넘게 지나서 로그아웃하면 옛 토큰을 쓸 수 없다는 것도 확인한다: 이 버그는 두 걸음이 같은 초 안에 있을 때만 나타난다.)
require_relative "support"

Reenact.empty!(Login)
still_good = ->(pause) do
  Login.delete_all
  Reenact.early_in_a_second
  login = Login.create!(name: "alice")
  old = login.token
  sleep pause
  login.sign_out_everywhere!
  !Login.for(old).nil?
end
at_once = still_good.call(0)
later = still_good.call(1.1)
abort "1초 넘게 지나서 로그아웃해도 옛 토큰을 쓸 수 있습니다" if later
Reenact.done(at_once)
