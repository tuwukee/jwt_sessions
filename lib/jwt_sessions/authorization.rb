# frozen_string_literal: true

module JWTSessions
  # Helpers for controllers: authorize the access or refresh token of a request. Outside Rails, define
  # request_headers, request_cookies and request_method (JWTSessions::RailsAuthorization does it for Rails).
  #
  # The authorize_*_request! helpers use the header if it is present, and the cookie only when there is no header.
  # The CSRF token is checked for cookies only, on requests other than GET and HEAD.
  #
  # @!method authorize_access_request!
  #   Authorizes the access token from the header or the cookie.
  #   @raise [Errors::Unauthorized]
  # @!method authorize_refresh_request!
  #   Authorizes the refresh token from the header or the cookie.
  #   @raise [Errors::Unauthorized]
  # @!method authorize_by_access_header!
  #   Authorizes the access token from the header only.
  #   @raise [Errors::Unauthorized]
  # @!method authorize_by_access_cookie!
  #   Authorizes the access token from the cookie only.
  #   @raise [Errors::Unauthorized]
  # @!method authorize_by_refresh_header!
  #   Authorizes the refresh token from the header only.
  #   @raise [Errors::Unauthorized]
  # @!method authorize_by_refresh_cookie!
  #   Authorizes the refresh token from the cookie only.
  #   @raise [Errors::Unauthorized]
  module Authorization
    CSRF_SAFE_METHODS = %w[GET HEAD].freeze
    TOKEN_TYPES = %w[access refresh].freeze

    protected

    TOKEN_TYPES.each do |token_type|
      define_method("authorize_#{token_type}_request!") do
        begin
          cookieless_auth(token_type)
        rescue Errors::Unauthorized
          cookie_based_auth(token_type)
        end

        authorize_request(token_type)
      end

      define_method("authorize_by_#{token_type}_cookie!") do
        cookie_based_auth(token_type)
        authorize_request(token_type)
      end

      define_method("authorize_by_#{token_type}_header!") do
        cookieless_auth(token_type)
        authorize_request(token_type)
      end
    end

    # Reads the access token of a refresh by access endpoint from the header or the cookie (with the CSRF check);
    # the token may be expired. Use claimless_payload and Session#refresh_by_access_payload in the action.
    # @raise [Errors::Unauthorized]
    def authorize_refresh_by_access_request!
      begin
        cookieless_auth(:access)
      rescue Errors::Unauthorized
        cookie_based_auth(:access)
      end

      invalid_authorization if refresh_by_access_invalid?
    end

    # Like authorize_refresh_by_access_request!, from the cookie only.
    # @raise [Errors::Unauthorized]
    def authorize_refresh_by_access_cookie!
      cookie_based_auth(:access)
      invalid_authorization if refresh_by_access_invalid?
    end

    # Like authorize_refresh_by_access_request!, from the header only.
    # @raise [Errors::Unauthorized]
    def authorize_refresh_by_access_header!
      cookieless_auth(:access)
    end

    private

    def invalid_authorization
      raise Errors::Unauthorized
    end

    def refresh_by_access_invalid?
      @_csrf_check && should_check_csrf? && !JWTSessions::Session.new.valid_access_request?(retrieve_csrf, claimless_payload)
    end

    def check_csrf(token_type)
      invalid_authorization if @_csrf_check && should_check_csrf? && !valid_csrf_token?(retrieve_csrf, token_type)
    end

    def should_check_csrf?
      !CSRF_SAFE_METHODS.include?(request_method)
    end

    # Define in the controller outside Rails.
    # @!visibility public
    # @return [Hash] request headers by name
    def request_headers
      raise Errors::Malconfigured, "request_headers is not implemented"
    end

    # Define in the controller outside Rails.
    # @!visibility public
    # @return [Hash] request cookies by name
    def request_cookies
      raise Errors::Malconfigured, "request_cookies is not implemented"
    end

    # Define in the controller outside Rails.
    # @!visibility public
    # @return [String] e.g. "GET"
    def request_method
      raise Errors::Malconfigured, "request_method is not implemented"
    end

    def valid_csrf_token?(csrf_token, token_type)
      JWTSessions::Session.new(session_claims).valid_csrf?(found_token, csrf_token, token_type)
    end

    def session_exists?(token_type)
      JWTSessions::Session.new(session_claims).session_exists?(found_token, token_type)
    end

    def cookieless_auth(token_type)
      @_csrf_check = false
      @_raw_token = token_from_headers(token_type)
    end

    def cookie_based_auth(token_type)
      @_csrf_check = true
      @_raw_token = token_from_cookies(token_type)
    end

    def retrieve_csrf
      token = request_headers[JWTSessions.csrf_header]
      raise Errors::Unauthorized, "CSRF token is not found" unless token
      token
    end

    def token_from_headers(token_type, required: true)
      raw_token = request_headers[JWTSessions.header_by(token_type)] || ""
      token = raw_token.split(" ")[-1]
      raise Errors::Unauthorized, "Token is not found" if !token && required

      token
    end

    def token_from_cookies(token_type, required: true)
      token = request_cookies[JWTSessions.cookie_by(token_type)]
      raise Errors::Unauthorized, "Token is not found" if !token && required

      token
    end

    # @!visibility public
    # @return [String, nil] the raw token of the request, after one of the authorize helpers
    def found_token
      @_raw_token
    end

    def fetch_access_token
      if respond_to?(:request_headers)
        token = token_from_headers(:access, required: false)
        return token if token
      end

      token_from_cookies(:access, required: false) if respond_to?(:request_cookies)
    end

    # The decoded and verified payload of the request token. On its own it doesn't check whether the session was
    # flushed or the CSRF token: use it after one of the authorize helpers.
    # @!visibility public
    # @return [Hash] an empty hash without a token
    # @raise [Errors::Unauthorized] if the token is invalid or expired
    def payload
      return @_payload if defined? @_payload

      claims = respond_to?(:token_claims) ? token_claims : {}
      token = found_token || fetch_access_token
      @_payload = token ? Token.decode(token, claims).first : {}
    end

    # The payload of the request token, with the signature verified but not the claims (e.g. an expired token).
    # @!visibility public
    # @return [Hash]
    # @raise [Errors::Unauthorized] if the token is invalid
    def claimless_payload
      @_claimless_payload ||= Token.decode!(found_token).first
    end

    def authorize_request(token_type)
      # triggers token decode and jwt claim checks
      payload

      invalid_authorization unless session_exists?(token_type)
      check_csrf(token_type)
    end

    def session_claims
      claims = respond_to?(:token_claims) ? token_claims : {}
      {
        access_claims: claims,
        refresh_claims: claims
      }
    end
  end
end
