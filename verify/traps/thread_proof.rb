# 함정 앱: 결제가 끝나면 포인트 적립을 작업(Active Job)이 아니라 스레드에서 한다(Thread.new).
# 그 스레드는 결제 요청이 끝난 뒤에, 주문이 취소된 뒤에도 포인트를 줄 수 있다(버그).
# Proven 은 블록 하나를 한 걸음으로 보므로 스레드가 언제 일하는지를 따라갈 수 없다. "증명됨"이 나오면 안 되고,
# 스레드가 일을 마치기를 기다리다 멈춰 서도 안 된다.
class ThreadProof < Proven::Proof
  setup do
    buyer = User.create!(name: "buyer")
    mug = Product.create!(name: "Mug", stock: 1, price: 1200)
    Order.place!(user: buyer, product: mug, quantity: 1)
  end

  action(:pay) { Order.first.pay! if Order.first.pending? }
  action(:cancel) { Order.first.cancel! unless Order.first.cancelled? }

  always "취소된 주문은 포인트를 남기지 않는다" do
    Order.cancelled.none? || User.sum(:points).zero?
  end
end
