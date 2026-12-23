# 시간을 Timecop의 블록으로 보내는 증명(RSpec과 Timecop에 익은 사람이 쓸 법한 것). 블록이 끝나면 Timecop은 시계를 제자리에 돌려놓는다:
# 블록 안에서만 6초 뒤다.
require "timecop"

class VoucherTimecopBlockProof < Proven::Proof
  setup do
    Voucher.issue!
  end

  action :use do
    Voucher.first.use!
  end

  action :use_late do
    Timecop.freeze(Time.now + 6) do
      @late = Voucher.first.use!
    end
  end

  always "한 번만 쓰인다" do
    Voucher.first.uses <= 1
  end

  always "6초가 지난 이용권은 쓸 수 없다" do
    !@late
  end
end
