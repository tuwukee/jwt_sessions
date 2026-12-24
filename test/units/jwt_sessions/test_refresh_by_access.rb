# frozen_string_literal: true

require "minitest/autorun"
require "jwt_sessions"

# Refresh by access as in the README controller:
# an authorization helper, then refresh_by_access_payload without a block.
class TestRefreshByAccess < Minitest::Test
  class RefreshController
    include JWTSessions::Authorization

    def initialize(helper, access_token, csrf: nil, transport: :header, namespace: nil, method: "POST")
      @helper = helper
      @namespace = namespace
      @method = method
      @headers = {}
      @cookies = {}
      if transport == :header
        @headers[JWTSessions.header_by(:access)] = "Bearer #{access_token}"
      else
        @cookies[JWTSessions.cookie_by(:access)] = access_token
        @headers[JWTSessions.csrf_header] = csrf
      end
    end

    def request_headers = @headers
    def request_cookies = @cookies
    def request_method = @method

    def create
      send(@helper)
      JWTSessions::Session.new(payload: claimless_payload, refresh_by_access_allowed: true, namespace: @namespace)
                          .refresh_by_access_payload
    end
  end

  # helper and the transport the access token is sent with
  FLOWS = {
    header: [:authorize_refresh_by_access_header!, :header],
    cookie: [:authorize_refresh_by_access_cookie!, :cookie],
    request_with_header: [:authorize_refresh_by_access_request!, :header],
    request_with_cookie: [:authorize_refresh_by_access_request!, :cookie]
  }.freeze

  def setup
    JWTSessions.signing_key = "abcdefghijklmnopqrstuvwxyzABCDEF"
  end

  def teardown
    JWTSessions::Session.flush_all
  end

  # the victim refreshes with one flow, the already used access token is replayed with any flow
  def test_already_used_access_token_is_rejected
    FLOWS.each_key do |victim_flow|
      FLOWS.each_key do |replay_flow|
        login = expired_login
        refresh(victim_flow, login)

        assert_raises JWTSessions::Errors::Unauthorized, "#{victim_flow}, then #{replay_flow}" do
          refresh(replay_flow, login)
        end
      end
    end
  end

  def test_already_used_access_token_sent_in_cookie_with_get_request_is_rejected
    %i[cookie request_with_cookie].each do |flow|
      login = expired_login
      refresh(flow, login)

      assert_raises JWTSessions::Errors::Unauthorized, flow.to_s do
        refresh(flow, login, method: "GET")
      end
    end
  end

  def test_latest_access_token_is_refreshed_after_each_refresh
    FLOWS.each_key do |flow|
      tokens = expired_login
      3.times { tokens = refresh(flow, tokens) }

      assert_equal 1, JWTSessions::Token.decode(tokens[:access]).first["user_id"], flow.to_s
    end
  end

  def test_session_is_refreshed_only_with_its_refresh_token_after_flush_namespaced_access_tokens
    FLOWS.each_key do |flow|
      session = JWTSessions::Session.new(payload: { "user_id" => 1 }, namespace: "ns", refresh_by_access_allowed: true)
      login = session.login
      session.flush_namespaced_access_tokens

      assert_raises JWTSessions::Errors::Unauthorized, flow.to_s do
        refresh(flow, login, namespace: "ns")
      end
      assert JWTSessions::Session.new(payload: { "user_id" => 1 }, namespace: "ns").refresh(login[:refresh])[:access]
    end
  end

  private

  def expired_login
    JWTSessions::Session.new(payload: { "user_id" => 1 }, access_exp: -60, refresh_by_access_allowed: true).login
  end

  # tokens are the hash returned by login or by a previous refresh
  def refresh(flow, tokens, namespace: nil, method: "POST")
    helper, transport = FLOWS.fetch(flow)
    RefreshController.new(
      helper, tokens[:access], csrf: tokens[:csrf], transport: transport, namespace: namespace, method: method
    ).create
  end
end
