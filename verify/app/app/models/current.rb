# Who is making the request that is being handled right now.
class Current < ActiveSupport::CurrentAttributes
  attribute :user
end
