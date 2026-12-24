# Proven 없이, 실제 시계로: POST /jottings 요청을 여섯 번, 쉬지 않고 잇달아 보낸다. 다섯 번 해서, 쓴 순서대로 보이지 않은 적이 있는가?
require_relative "support"
require "action_dispatch/testing/integration"

Reenact.empty!(Jotting)
agent = { "User-Agent" => "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36" }
out_of_order = 5.times.count do
  Jotting.delete_all
  browser = ActionDispatch::Integration::Session.new(Rails.application)
  6.times do
    browser.post("/jottings", headers: agent)
    abort "요청이 실패했습니다: #{browser.response.status}" unless browser.response.status == 201
  end
  Jotting.timeline.pluck(:number) != [1, 2, 3, 4, 5, 6]
end
Reenact.done(out_of_order.positive?)
