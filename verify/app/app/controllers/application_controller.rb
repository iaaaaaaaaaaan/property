class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  private
    def current_user
      @current_user ||= User.find_by(id: session[:user_id])
    end

    def require_login
      head :unauthorized unless current_user
    end

    def require_admin
      head :forbidden unless current_user&.admin?
    end
end
