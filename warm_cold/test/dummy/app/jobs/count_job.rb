class CountJob < ActiveJob::Base
  def perform(board) = board.update!(cards_seen: board.cards.count)
end
