class SessionsController < ActionController::Base
  def create
    session[:user_id] = User.find(params[:user_id]).id
    head :created
  end
end
