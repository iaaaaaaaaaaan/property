class LineItemsController < ApplicationController
  def create
    order = current_user.cart
    order.line_items.create!(product: Product.find(params[:product_id]), quantity: params[:quantity])
    order.recalculate!
    redirect_to order
  end
end
