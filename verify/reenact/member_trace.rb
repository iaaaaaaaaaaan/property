# Proven이 찾은 반례의 걸음(join, sign_in)을, Proven 없이 실제 앱에서 그대로 밟는다. 비밀번호의 솔트는 여기서도 새로 뽑힌다.
require_relative "support"

Reenact.empty!(Member)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "방문 수는 맞는 비밀번호로 들어온 횟수다"
right = 0
Reenact.recipe.each do |step|
  case step.fetch("action")
  when "join" then Member.create!(email: "kim@example.com", password: "secret") unless Member.exists?
  when "sign_in"
    password = step.fetch("args").fetch("password")
    right += 1 if password == "secret" && Member.exists?
    Member.sign_in!("kim@example.com", password)
  else abort "모르는 행동: #{step["action"]}"
  end
end
Reenact.done(Member.sum(:visits) != right)
