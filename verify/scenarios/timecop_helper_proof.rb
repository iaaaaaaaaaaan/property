# test_helper가 하듯이, 이 파일을 읽을 때 Timecop으로 시간을 멈춰 둔다. Timecop은 여기서 처음 읽힌다: 증명 파일을 읽는 동안에도
# 시계의 문에는 Proven이 듣는 메서드가 걸려 있고, Timecop은 그 위에 제 메서드를 얹는다.
# 세계 안에서 앱이 보는 것은 Proven의 시계다. 멈춰 둔 2020년이 아니다.
require "timecop"
Timecop.freeze(Time.utc(2020, 1, 1))

class TimecopHelperProof < Proven::Proof
  setup do
    Product.create!(name: "p", stock: 1, price: 1)
  end

  action :restock do
    Product.first.increment!(:stock)
  end

  always "재고는 줄지 않는다" do
    Product.first.stock >= 1
  end

  bound "재고 3까지" do
    Product.first.stock <= 3
  end
end
