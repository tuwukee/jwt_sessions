# frozen_string_literal: true

# An API controller: CSRF protection for the cookie transport comes from jwt_sessions (the X-CSRF-Token header),
# not from Rails' protect_from_forgery.
class ApplicationController < ActionController::API
  include JWTSessions::RailsAuthorization
  rescue_from JWTSessions::Errors::Unauthorized, with: :not_authorized

  private

  def current_user
    @current_user ||= User.find(payload['user_id'])
  end

  def not_authorized
    render json: { error: 'Not authorized' }, status: :unauthorized
  end
end
