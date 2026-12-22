class Board < ApplicationRecord
  has_many :cards
  before_create { self.slug ||= SecureRandom.alphanumeric(12) }
  after_update { Rails.cache.delete("menu") }
  after_update { Rails.cache.delete("front") if Rails.configuration.x.fixed }
  after_update { cards.touch_all if Rails.configuration.x.fixed && saved_change_to_name? }

  def to_param = slug
  def move_to(position) = Rails.configuration.x.fixed ? update!(position:) : update_column(:position, position)
end
