# 시간을 Timecop으로 보내는 증명(RSpec과 Timecop에 익은 사람이 쓸 법한 것). Timecop은 제 시계를 Proven의 시계 밑에 두고
# 움직인다: 앱은 Proven의 시계를 보므로 6초는 흐르지 않았고, 이용권은 아직 쓸 수 있다.
class VoucherTimecopProof < Proven::Proof
  setup do
    Voucher.issue!
  end

  action :use_late do
    Timecop.travel(Time.now + 6)
    @late = Voucher.first.use!
  end

  always "6초가 지난 이용권은 쓸 수 없다" do
    !@late
  end
end
