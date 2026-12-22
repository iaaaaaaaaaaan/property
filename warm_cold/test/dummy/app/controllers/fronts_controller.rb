# Cached for visitors only, the way many public sites do it.
class FrontsController < ActionController::Base
  def show = render(plain: session[:user_id] ? names : Rails.cache.fetch("front") { names })

  private
    def names = "Boards: #{Board.order(:id).pluck(:name).join(",")}"
end
