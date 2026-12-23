# Proven이 찾은 반례의 걸음(write)을, Proven 없이 실제 앱에서 실제 시계로 그대로 밟는다.
# 같은 초 안에서만 나타나는 반례라서, 실제 시계가 초의 앞부분에 올 때까지 기다렸다가 곧바로 이어 밟는다.
require_relative "support"

Reenact.empty!(Note)
abort "모르는 성질: #{Reenact.property}" unless Reenact.property == "latest는 마지막에 쓴 메모다"
Reenact.early_in_a_second
Reenact.recipe.each do |step|
  abort "모르는 행동: #{step["action"]}" unless step.fetch("action") == "write"

  begin
    Note.write!(step.fetch("args").fetch("body"))
  rescue Note::TooFast
    # 거절해도 된다
  end
end
Reenact.done(Note.latest != Note.order(:id).last)
