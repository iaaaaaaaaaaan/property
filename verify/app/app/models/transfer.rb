# Ledger entry written once per successful transfer.
class Transfer < ApplicationRecord
  belongs_to :source, class_name: "Account"
  belongs_to :destination, class_name: "Account"

  validates :amount, numericality: { only_integer: true }
end
