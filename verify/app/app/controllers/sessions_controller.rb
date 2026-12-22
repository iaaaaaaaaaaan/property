# Demo sign-in: the shop trusts the name. Real credentials are out of scope for this app.
class SessionsController < ApplicationController
  def create
    user = User.find_by(name: params[:name])
    return head :unauthorized unless user

    reset_session
    session[:user_id] = user.id
    head :no_content
  end

  def destroy
    reset_session
    head :no_content
  end
end
