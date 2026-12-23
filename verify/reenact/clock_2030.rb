# 앱이 부팅하기 전에 읽혀서(RUBYOPT=-r...), 기계의 시계를 2030년 6월 1일로 옮겨 놓는다. Proven은 쓰지 않는다.
# 부팅할 때 Time.method(:now)를 쥐어 두는 앱도 '2030년에 시작한 앱'이 되게 하려는 것이다: 그런 앱의 시계는
# 부팅이 끝난 뒤에 Rails의 travel_to로 옮겨도 따라오지 않는다.
class << Time
  alias_method :machine_now, :now

  AHEAD_OF_THE_MACHINE = Time.utc(2030, 6, 1) - Time.now

  def now(...) = machine_now(...) + AHEAD_OF_THE_MACHINE
end
