# A wallet. Balances only ever change through TransferFunds.
class Account < ApplicationRecord
  belongs_to :user
  has_many :outgoing_transfers, class_name: "Transfer", foreign_key: :source_id, inverse_of: :source
  has_many :incoming_transfers, class_name: "Transfer", foreign_key: :destination_id, inverse_of: :destination

  validates :balance, numericality: { only_integer: true }
end
