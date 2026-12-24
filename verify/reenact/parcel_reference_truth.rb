# Proven 없이, 실제 시계로: 소포를 접수하고 5밀리초 뒤에 하나 더 접수한다. 스무 번 해서, 소포가 둘이 된 적이 있는가?
# ("소포는 하나뿐이다"는 그러면 참이 아니다. 같은 밀리초에 접수한 둘은 한 소포가 되므로 "접수한 만큼 있다"도 언제나 참은 아니다.)
require_relative "support"

Reenact.empty!(Parcel)
two = 20.times.count do
  Parcel.delete_all
  Parcel.register!
  sleep 0.005
  Parcel.register!
  Parcel.count > 1
end
Reenact.done(two.positive?)
