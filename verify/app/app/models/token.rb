# An API token. Only a digest is stored, in a binary column.
class Token < ApplicationRecord
  validates :label, presence: true

  # Looks a token up by its digest.
  def self.authenticate(digest)
    find_by(digest: digest)
  end

  # Replaces the stored digest (bulk form, as used by the rotation job).
  def self.rotate!(label, digest)
    where(label: label).update_all(["digest = ?", digest])
  end
end
