# 사람이 소유하는 파일입니다. 이 앱에서 언제나 참이어야 하는 것을 적습니다.
Property.configure do |property|
  property.actors { User.order(:name) }
  property.label(&:name)
  property.sign_in { |session, user| session.post "/session", params: { user_id: user.id } }

  property.always("주문 합계는 음수가 아니다") { Order.where("total_cents < 0").none? }
  property.always("재고는 음수가 아니다") { Product.where("stock < 0").none? }
  property.always("결제된 주문에는 결제가 정확히 하나 있다") { Order.paid.all? { |order| order.payments.count == 1 } }
  property.always("결제 금액은 주문 합계와 같다") { Payment.joins(:order).where("payments.amount_cents != orders.total_cents").none? }
end
