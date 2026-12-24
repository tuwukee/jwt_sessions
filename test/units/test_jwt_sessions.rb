# frozen_string_literal: true

require "minitest/autorun"
require "jwt_sessions"

class TestJWTSessions < Minitest::Test
  def test_default_settings
    assert_equal JWTSessions::DEFAULT_REDIS_HOST, JWTSessions.redis_host
    assert_equal JWTSessions::DEFAULT_REDIS_DB_NAME, JWTSessions.redis_db_name
    assert_equal JWTSessions::DEFAULT_TOKEN_PREFIX, JWTSessions.token_prefix
    assert_equal JWTSessions::DEFAULT_ALGORITHM, JWTSessions.algorithm
    assert_equal JWTSessions::DEFAULT_ACCESS_EXP_TIME, JWTSessions.access_exp_time
    assert_equal JWTSessions::DEFAULT_REFRESH_EXP_TIME, JWTSessions.refresh_exp_time
    assert_equal JWTSessions::DEFAULT_ACCESS_COOKIE, JWTSessions.access_cookie
    assert_equal JWTSessions::DEFAULT_REFRESH_COOKIE, JWTSessions.refresh_cookie
    assert_equal JWTSessions::DEFAULT_ACCESS_HEADER, JWTSessions.access_header
    assert_equal JWTSessions::DEFAULT_REFRESH_HEADER, JWTSessions.refresh_header
    assert_equal JWTSessions::DEFAULT_CSRF_HEADER, JWTSessions.csrf_header
  end

  def test_short_signing_key_warns
    assert_output(nil, /shorter than 32 bytes/) { JWTSessions.signing_key = "secret" }
    assert_output(nil, "") { JWTSessions.signing_key = "a" * 32 }
  end

  def test_none_algorithm_warns
    assert_output(nil, /disables the signature verification/) { JWTSessions.algorithm = JWTSessions::NONE }
    assert_output(nil, "") { JWTSessions.algorithm = "HS256" }
  ensure
    JWTSessions.algorithm = JWTSessions::DEFAULT_ALGORITHM
  end

  def test_signing_key
    JWTSessions.encryption_key = nil
    assert_raises JWTSessions::Errors::Malconfigured do
      JWTSessions.private_key
    end

    assert_raises JWTSessions::Errors::Malconfigured do
      JWTSessions.public_key
    end
  end

  def test_by_token_type
    assert_equal JWTSessions.access_header, JWTSessions.header_by("access")
    assert_equal JWTSessions.refresh_header, JWTSessions.header_by("refresh")
    assert_equal JWTSessions.access_cookie, JWTSessions.cookie_by("access")
    assert_equal JWTSessions.refresh_cookie, JWTSessions.cookie_by("refresh")
  end
end
