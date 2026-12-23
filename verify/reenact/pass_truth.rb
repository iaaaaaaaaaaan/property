# Proven 없이, 빈 테스트 DB에서: 초의 뒷부분에 표를 끊고 곧바로 써 본다. 바로 쓸 수 있어야 한다.
# (초의 앞부분에 끊은 표는 바로 쓸 수 있다는 것도 확인한다: 버그는 초의 뒤쪽 절반에서만 나타난다.)
require_relative "support"

Reenact.empty!(Pass)
Pass.issue!
Pass.delete_all
usable = ->(range) do
  sleep 0.002 until range.cover?(Time.now.to_f % 1)
  pass = Pass.issue!
  pass.valid_from <= Time.current
end
early = usable.call(0.05..0.3)
late = usable.call(0.6..0.9)
abort "초의 앞부분에 끊은 표도 바로 쓸 수 없습니다" unless early
Reenact.done(!late)
