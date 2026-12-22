class User < ApplicationRecord
  has_many :orders

  def cart
    orders.cart.first || orders.create!
  end
end
