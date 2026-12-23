# Proven을 쓰지 않고 실제 앱에 요청을 차례로 보낸다: 브라우저를 신뢰한다고 표시한 뒤 다시 로그인하면
# 그 신뢰가 풀리는가(풀리면 이 앱은 세션 id 가 "어느 값인지"에 기대고 있는 것이다).
require_relative "support"

Reenact.empty!(User, TrustedDevice)
User.create!(name: "owner")
browser = ActionDispatch::Integration::Session.new(Rails.application)
log_in = lambda do
  browser.post "/session", params: { name: "owner" }
  abort "로그인 실패" unless browser.response.status == 204
end
trusted = lambda do
  browser.get "/device"
  browser.response.parsed_body.fetch("trusted")
end

log_in.call
browser.post "/device/trust"
abort "신뢰 표시 실패" unless browser.response.status == 204 && trusted.call
log_in.call
Reenact.done(!trusted.call)
