# One line of the audit trail. Written once, never changed.
class AuditEvent < AuditRecord
  validates :kind, presence: true
  validates :amount, numericality: { only_integer: true, greater_than: 0 }
end
