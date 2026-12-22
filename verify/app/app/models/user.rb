class User < ApplicationRecord
  has_many :accounts, dependent: :restrict_with_exception
  has_many :orders, dependent: :restrict_with_exception
  has_many :documents, foreign_key: :owner_id, inverse_of: :owner, dependent: :destroy

  validates :name, presence: true, uniqueness: true
end
