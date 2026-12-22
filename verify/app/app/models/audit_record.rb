# Models that live in the separate audit database.
class AuditRecord < ActiveRecord::Base
  self.abstract_class = true

  connects_to database: { writing: :audit }
end
