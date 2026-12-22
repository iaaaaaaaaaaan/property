class Card < ApplicationRecord
  belongs_to :board, touch: true
  after_create_commit { CountJob.perform_later(board) }
end
