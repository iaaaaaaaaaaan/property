# 행사: 기한이 지난 행사는 어디에서도 보이지 않고(default_scope), 쓸 수도 없다.
# 인자는 모델 클래스다(offer: Offer). 그 모델의 default_scope가 시각에 달려 있어도, "모든 Offer"는 그 순간의 것이어야 한다.
class OfferProof < Proven::Proof
  setup do
    Offer.create!(code: "SPRING", expires_at: 1.day.from_now)
    @started = Time.current
  end

  action :next_day do
    travel 1.day if Time.current < @started + 2.days # 이틀 뒤까지만 가 본다
  end

  action :redeem, offer: Offer do |offer:|
    assert_operator offer.expires_at, :>, Time.current, "기한이 지난 행사는 보이지 않아야 한다"
    offer.redeem!
  end

  bound "행사는 두 번까지 써 본다" do
    Offer.unscoped.maximum(:uses) <= 2
  end

  sometimes "행사가 쓰인다" do
    Offer.unscoped.where("uses > 0").exists?
  end
end
