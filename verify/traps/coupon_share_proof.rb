# 쿠폰은 정해진 횟수보다 많이 쓸 수 없다.
# 이 앱에는 서로 상관없는 두 가지가 있다: (1) 문서를 공유하면 무작위 링크를 적는다(실행할 때마다 다른 값),
# (2) 쿠폰을 한 번 더 쓰게 해 주는, 완전히 결정적인 버그. (1) 때문에 탐색을 믿을 수 없게 돼도 (2)는 찾아내야 한다:
# 반례는 다섯 걸음이다.
class CouponShareProof < Proven::Proof
  setup do
    Document.create!(owner: User.create!(name: "alice"), title: "Plan")
    Coupon.create!(code: "SAVE", max_uses: 4, expires_at: Time.utc(2100, 1, 1))
  end

  action :redeem do
    Coupon.redeem!("SAVE")
  rescue Coupon::NotRedeemable
    # 거절해도 된다
  end

  action :share, document: Document do |document:|
    document.share! if document.body.nil?
  end

  always "쿠폰은 정해진 횟수까지만 쓴다" do
    Coupon.unscoped.where("uses > max_uses").none?
  end
end
