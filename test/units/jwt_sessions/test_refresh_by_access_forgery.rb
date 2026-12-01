# frozen_string_literal: true

require "minitest/autorun"
require "jwt_sessions"
require "json"
require "base64"

# Mirrors the refresh-by-access controller from the README on a stub request.
class TestRefreshByAccessForgery < Minitest::Test
  class RefreshController
    include JWTSessions::Authorization

    def initialize(headers: {}, cookies: {}, method: "POST")
      @headers = headers
      @cookies = cookies
      @method = method
    end

    def request_headers = @headers
    def request_cookies = @cookies
    def request_method = @method

    def create(transport)
      transport == :header ? authorize_refresh_by_access_header! : authorize_refresh_by_access_request!
      session = JWTSessions::Session.new(payload: claimless_payload, refresh_by_access_allowed: true)
      session.refresh_by_access_payload
    end
  end

  def setup
    JWTSessions.signing_key = "abcdefghijklmnopqrstuvwxyzABCDEF"
    @login = JWTSessions::Session.new(
      payload: { "user_id" => 1, "role" => "user" }, refresh_by_access_allowed: true
    ).login
  end

  def teardown
    JWTSessions::Session.flush_all
  end

  def test_forged_claims_are_not_re_signed
    %i[header cookie].each do |transport|
      forged = forge(@login[:access], "user_id" => 2, "role" => "admin")

      assert_raises(JWTSessions::Errors::Unauthorized, "#{transport} transport") do
        controller(transport, forged).create(transport)
      end
    end
  end

  def test_expired_access_token_is_refreshed
    %i[header cookie].each do |transport|
      session = JWTSessions::Session.new(
        payload: { "user_id" => 1, "role" => "user" }, access_exp: -60, refresh_by_access_allowed: true
      )
      login = session.login
      assert_raises(JWTSessions::Errors::Expired) { JWTSessions::Token.decode(login[:access]) }

      tokens = controller(transport, login[:access], login[:csrf]).create(transport)
      refreshed = JWTSessions::Token.decode(tokens[:access]).first

      assert_equal 1, refreshed["user_id"], "#{transport} transport"
      assert_equal "user", refreshed["role"], "#{transport} transport"
    end
  end

  private

  def controller(transport, access, csrf = @login[:csrf])
    if transport == :header
      RefreshController.new(headers: { JWTSessions.header_by(:access) => "Bearer #{access}" })
    else
      RefreshController.new(
        cookies: { JWTSessions.cookie_by(:access) => access },
        headers: { JWTSessions.csrf_header => csrf }
      )
    end
  end

  def forge(token, claims)
    header, body, = token.split(".")
    decoded = JSON.parse(Base64.urlsafe_decode64(body + "=" * ((4 - body.length % 4) % 4)))
    forged_body = Base64.urlsafe_encode64(decoded.merge(claims).to_json, padding: false)
    [header, forged_body, Base64.urlsafe_encode64("junk", padding: false)].join(".")
  end
end
