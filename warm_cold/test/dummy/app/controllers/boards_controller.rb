class BoardsController < ApplicationController
  after_action :cache_page, only: :menu
  before_action(only: %i[ show update move ]) { @board = Board.find_by!(slug: params[:slug]) }

  def show = fresh_when(@board)
  def update = (@board.update!(params.expect(board: %i[ name ])); redirect_to(board_path(@board)))
  def move = (@board.move_to(params[:position]); head(:ok))
  def stats = render(plain: Rails.cache.fetch("stats", expires_in: 5.minutes) { Card.includes(:board).order(:id).to_a }.map { |card| card.board.name }.join(","))
  def menu = render(plain: Rails.cache.fetch("menu") { Board.order(:id).pluck(:name).join(",") })
  def plain = render(plain: "#{Board.count} #{SecureRandom.hex} #{Time.now.to_f}")
end
