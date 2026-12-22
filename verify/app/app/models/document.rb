class Document < ApplicationRecord
  belongs_to :owner, class_name: "User"

  validates :title, presence: true

  scope :visible_to, ->(user) { user.admin? ? all : where(confidential: false).or(where(owner: user)) }

  def visible_to?(user)
    user.admin? || !confidential? || owner_id == user.id
  end

  def editable_by?(user)
    user.admin? || owner_id == user.id
  end
end
