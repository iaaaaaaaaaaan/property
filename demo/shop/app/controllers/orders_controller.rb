class OrdersController < ApplicationController
  def index
    @orders = current_user.orders.order(:id)
  end

  # 심어 둔 버그 3: 주문의 소유자를 확인하지 않는다 (show, pay).
  def show
    @order = Order.find(params[:id])
  end

  def coupon
    order = current_user.orders.find(params[:id])
    order.update!(coupon: Coupon.find_by(code: params[:code]))
    order.recalculate!
    redirect_to order
  end

  def pay
    order = Order.find(params[:id])
    # 심어 둔 버그 4: 재고가 충분한지 확인하지 않는다.
    order.line_items.each { |item| item.product.decrement!(:stock, item.quantity) }
    # 심어 둔 버그 5: 이미 결제된 주문도 다시 결제된다.
    Payment.create!(order: order, amount_cents: order.total_cents)
    # 심어 둔 버그 6: 검증을 건너뛰어 paid_at 없는 결제 주문이 저장된다.
    order.update_columns(status: "paid")
    redirect_to order
  end
end
