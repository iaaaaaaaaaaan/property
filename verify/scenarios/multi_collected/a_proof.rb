# 반복문으로 만들어 어디에도 담아 두지 않은 증명. Ruby 는 아무도 붙들지 않는 클래스를 다음 GC 때
# 치워 버린다(부모 클래스가 자식을 약하게만 기억한다). 그래도 하나도 빠짐없이 실행해야 한다.
def proven_scenario_stock_proofs
  %w[잔액 재고 포인트 쿠폰 주문 문서].each do |what|
    Class.new(Proven::Proof) do
      setup { User.create!(name: "alice") }
      always("#{what}: 거짓") { false }
    end
  end
  nil
end

proven_scenario_stock_proofs
4.times { GC.start }
