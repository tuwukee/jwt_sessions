# frozen_string_literal: true

require "minitest/autorun"
require "jwt_sessions"

class TestMemoryStoreAdapter < Minitest::Test
  attr_reader :store

  def setup
    @store = JWTSessions::StoreAdapters.build_by_name(:memory)
  end

  def test_error_on_unknown_option
    assert_raises ArgumentError do
      JWTSessions::StoreAdapters::MemoryStoreAdapter.new(something: "something")
    end
  end

  def test_persist_and_fetch_access
    store.persist_access("uid", "csrf", Time.now.to_i + 3600)
    assert_equal({ csrf: "csrf" }, store.fetch_access("uid"))

    store.persist_access("uid", "csrf", Time.now.to_i - 3600)
    assert_equal({}, store.fetch_access("uid"))
  end

  def test_persist_and_fetch_refresh
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: ""
    )
    refresh = store.fetch_refresh("uid", "")
    assert_equal "csrf", refresh[:csrf]

    expiration = Time.now.to_i - 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: ""
    )
    refresh = store.fetch_refresh("uid", "")
    assert_nil refresh[:csrf]
  end

  def test_update_refresh
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: ""
    )
    assert store.update_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf2",
      namespace: ""
    )
    refresh = store.fetch_refresh("uid", "")
    assert_equal "csrf2", refresh[:csrf]
  end

  def test_update_refresh_after_destroy
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: ""
    )
    store.destroy_refresh("uid", "")

    refute store.update_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf2",
      namespace: ""
    )
    assert_equal({}, store.fetch_refresh("uid", ""))
  end

  def test_all_refresh_tokens
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "ns"
    )
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "ns2"
    )
    refresh_tokens = store.all_refresh_tokens("ns")
    assert_equal 1, refresh_tokens.count
  end

  def test_destroy_refresh
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: ""
    )
    store.destroy_refresh("uid", "")
    refresh = store.fetch_refresh("uid", "")
    assert_equal({}, refresh)
  end

  def test_destroy_access
    store.persist_access("uid", "csrf", Time.now.to_i + 3600)
    store.destroy_access("uid")
    assert_equal({}, store.fetch_access("uid"))
  end

  def test_all_refresh_tokens_report_their_namespace
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "ns"
    )

    assert_equal "ns", store.all_refresh_tokens(nil).fetch("uid")[:namespace]
  end

  def test_all_refresh_tokens_skips_expired_tokens
    # persisting a token purges the expired ones of its namespace, so the active token goes first
    store.persist_refresh(
      uid: "active",
      access_expiration: Time.now.to_i + 3600,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: Time.now.to_i + 3600,
      namespace: "ns"
    )
    store.persist_refresh(
      uid: "expired",
      access_expiration: Time.now.to_i - 10,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: Time.now.to_i - 10,
      namespace: "ns"
    )

    assert_equal ["active"], store.all_refresh_tokens(nil).keys
  end

  def test_fetch_refresh_first_match_returns_namespace
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "ns"
    )

    assert_equal "ns", store.fetch_refresh("uid", nil, true)[:namespace]

    JWTSessions.signing_key = "abcdefghijklmnopqrstuvwxyzABCDEF"
    JWTSessions::RefreshToken.find("uid", store, nil, first_match: true).destroy
    assert_equal({}, store.fetch_refresh("uid", "ns"))
  end

  def test_update_refresh_with_expected_access_uid
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid", access_expiration: expiration, access_uid: "access_uid", csrf: "csrf", expiration: expiration
    )
    fields = { uid: "uid", access_expiration: expiration, access_uid: "new_access_uid", csrf: "csrf2" }

    refute store.update_refresh(**fields, expected_access_uid: "other_access_uid")
    assert_equal "access_uid", store.fetch_refresh("uid", "")[:access_uid]

    assert store.update_refresh(**fields, expected_access_uid: "access_uid")
    assert_equal "new_access_uid", store.fetch_refresh("uid", "")[:access_uid]
  end
end
