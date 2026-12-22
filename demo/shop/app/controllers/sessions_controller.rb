class SessionsController < ApplicationController
  skip_before_action :require_login

  def new
    @users = User.order(:name)
  end

  def create
    session[:user_id] = User.find(params[:user_id]).id
    redirect_to root_path
  end
end
