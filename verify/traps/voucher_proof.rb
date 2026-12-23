# 이용권은 5초 동안, 한 번만 쓸 수 있다. 앱은 부팅할 때 쥐어 둔 시계(config.x.now = Time.method(:now))로 만료를 따진다.
# 그 메서드 객체도 앱에서는 Time.now와 같은 시계다: 6초 뒤에 온 이용권은 쓸 수 없어야 한다.
class VoucherProof < Proven::Proof
  clock Time.utc(2030, 1, 1)

  setup do
    Voucher.issue!
  end

  action :use do
    Voucher.first.use!
  end

  action :use_late do
    travel 6.seconds
    @late = Voucher.first.use!
    @lates = @lates.to_i + 1
  end

  always "한 번만 쓸 수 있다" do
    Voucher.first.uses <= 1
  end

  always "6초가 지난 이용권은 쓸 수 없다" do
    !@late
  end

  sometimes "제때 온 이용권은 쓸 수 있다" do
    Voucher.first.uses == 1
  end

  bound "늦게 쓰기는 두 번까지" do
    @lates.to_i <= 2
  end
end
