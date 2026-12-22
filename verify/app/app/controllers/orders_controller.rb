class OrdersController < ApplicationController
  before_action :require_login
  before_action :require_admin, only: :ship
  before_action :set_order, only: %i[ pay ship cancel ]

  rescue_from Order::OutOfStock, Order::InvalidTransition, ActiveRecord::RecordInvalid do |error|
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def create
    product = Product.find(params[:product_id])
    order = Order.place!(user: current_user, product: product, quantity: Integer(params[:quantity], exception: false))
    render json: order_json(order), status: :created
  end

  def pay
    @order.pay!
    render json: order_json(@order)
  end

  def ship
    @order.ship!
    render json: order_json(@order)
  end

  def cancel
    @order.cancel!
    render json: order_json(@order)
  end

  private
    def set_order
      @order = Order.find(params[:id])
      head :forbidden unless current_user.admin? || @order.user_id == current_user.id
    end

    def order_json(order)
      { id: order.id, status: order.status, quantity: order.quantity }
    end
end
