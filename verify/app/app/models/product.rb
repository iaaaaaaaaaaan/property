class Product < ApplicationRecord
  has_many :orders, dependent: :restrict_with_exception

  validates :name, presence: true
  validates :stock, numericality: { only_integer: true }
  validates :price, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
