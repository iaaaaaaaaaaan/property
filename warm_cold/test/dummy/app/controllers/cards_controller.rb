class CardsController < ApplicationController
  before_action { @board = Board.find_by!(slug: params[:board_slug]) }

  def index = @cards = @board.cards
  def create = (@board.cards.create!(title: params[:title]); head(:created))
end
