# Proven이 찾은 반례의 걸음(log_in / trust / look)을, Proven 없이 브라우저 하나로 실제 앱에서 그대로 밟는다.
# 증명이 기억하는 것(@trusted)도 증명과 똑같이 따라가며, look 이 보여 주는 값과 달라지면 깨진 것이다.
require_relative "support"

Reenact.empty!(User, TrustedDevice)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "행동 look 안의 단언은 언제나 통과한다"
User.create!(name: "owner")
browser = ActionDispatch::Integration::Session.new(Rails.application)
remembered = false
broken = false
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "log_in"
    browser.post "/session", params: { name: "owner" }
    abort "로그인 실패" unless browser.response.status == 204
  when "trust"
    browser.post "/device/trust"
    remembered = true if browser.response.status == 204
  when "look"
    browser.get "/device"
    next if browser.response.status == 401

    broken ||= browser.response.parsed_body.fetch("trusted") != remembered
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(broken)
