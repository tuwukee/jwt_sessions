# frozen_string_literal: true

require "minitest/autorun"
require "jwt_sessions"

class TestRefreshTokenRotation < Minitest::Test
  PAYLOAD = { "user_id" => 1 }.freeze
  REFRESH_PAYLOAD = { "user_id" => 1, "role" => "user" }.freeze

  def setup
    JWTSessions.signing_key = "test-signing-key-of-at-least-32-bytes"
    JWTSessions.rotate_refresh_tokens = true
  end

  def teardown
    JWTSessions.rotate_refresh_tokens = false
    JWTSessions.refresh_token_grace_period = 0
    JWTSessions.flush_on_refresh_token_reuse = false
  end

  def test_refresh_without_rotation
    JWTSessions.rotate_refresh_tokens = false
    each_store do |store|
      tokens = login(store)

      refute_includes refresh(store, tokens[:refresh]).keys, :refresh
      assert refresh(store, tokens[:refresh])[:access], "the same refresh token can be used again"
    end
  end

  def test_each_refresh_returns_a_new_refresh_token
    each_store do |store|
      tokens = login(store)

      refreshed = refresh(store, tokens[:refresh])

      refute_equal tokens[:refresh], refreshed[:refresh]
      assert_equal tokens[:refresh_expires_at], refreshed[:refresh_expires_at]
      assert refresh(store, refreshed[:refresh])[:refresh]
    end
  end

  def test_used_refresh_token_is_rejected
    each_store do |store|
      tokens = login(store)
      refresh(store, tokens[:refresh])

      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
    end
  end

  def test_new_refresh_token_keeps_the_claims_and_the_expiration
    each_store do |store|
      tokens = login(store)
      original = decode(tokens[:refresh])

      rotated = decode(refresh(store, refresh(store, tokens[:refresh])[:refresh])[:refresh])

      assert_equal original.except("refresh_version"), rotated.except("refresh_version")
      assert_equal "user", rotated["role"]
      assert_equal 2, rotated["refresh_version"]
    end
  end

  def test_concurrent_refreshes_with_the_same_refresh_token
    each_store do |store|
      tokens = login(store)
      racing_store = store.dup
      racing_store.define_singleton_method(:rotate_refresh) do |**fields|
        # another request refreshes with the same token right before this one is written
        JWTSessions::Session.new(payload: PAYLOAD, store: store).refresh(tokens[:refresh])
        super(**fields)
      end

      assert_raises JWTSessions::Errors::Unauthorized do
        JWTSessions::Session.new(payload: PAYLOAD, store: racing_store).refresh(tokens[:refresh])
      end
    end
  end

  def test_previous_refresh_token_within_the_grace_period
    JWTSessions.refresh_token_grace_period = 10
    each_store do |store|
      tokens = login(store)
      refreshed = refresh(store, tokens[:refresh])

      retried = refresh(store, tokens[:refresh])

      assert_equal decode(refreshed[:refresh])["refresh_version"], decode(retried[:refresh])["refresh_version"]
      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
      assert refresh(store, refreshed[:refresh])[:refresh], "the newer token stays valid"
    end
  end

  def test_previous_refresh_token_after_the_grace_period
    JWTSessions.refresh_token_grace_period = 1
    each_store do |store|
      tokens = login(store)
      refresh(store, tokens[:refresh])
      sleep 2.1

      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
    end
  end

  def test_reuse_of_a_refresh_token_flushes_the_session
    JWTSessions.flush_on_refresh_token_reuse = true
    each_store do |store|
      tokens = login(store)
      refreshed = refresh(store, tokens[:refresh])

      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, refreshed[:refresh]) }
      assert_raises(JWTSessions::Errors::Unauthorized) do
        JWTSessions::AccessToken.find(decode(refreshed[:access])["uid"], store)
      end
    end
  end

  # the authorization helpers check the session with a Session without namespace, across all namespaces
  def test_reuse_of_a_refresh_token_flushes_a_namespaced_session
    JWTSessions.flush_on_refresh_token_reuse = true
    each_store do |store|
      tokens = JWTSessions::Session.new(payload: PAYLOAD, namespace: "ns", access_exp: -60, store: store).login
      refreshed = JWTSessions::Session.new(payload: PAYLOAD, namespace: "ns", store: store).refresh(tokens[:refresh])

      refute JWTSessions::Session.new(store: store).session_exists?(tokens[:refresh], :refresh)

      assert_raises JWTSessions::Errors::Unauthorized do
        JWTSessions::Session.new(payload: PAYLOAD, namespace: "ns", store: store).refresh(refreshed[:refresh])
      end
    end
  end

  def test_reuse_without_flush_keeps_the_session
    each_store do |store|
      tokens = login(store)
      refreshed = refresh(store, tokens[:refresh])

      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
      assert JWTSessions::AccessToken.find(decode(refreshed[:access])["uid"], store)
      assert refresh(store, refreshed[:refresh])[:refresh]
    end
  end

  def test_refresh_replaces_the_previous_access_token
    each_store do |store|
      tokens = login(store)

      refreshed = refresh(store, tokens[:refresh])

      assert_raises(JWTSessions::Errors::Unauthorized) do
        JWTSessions::AccessToken.find(decode(tokens[:access])["uid"], store)
      end
      assert JWTSessions::AccessToken.find(decode(refreshed[:access])["uid"], store)
    end
  end

  def test_session_created_without_rotation_starts_rotating
    each_store do |store|
      JWTSessions.rotate_refresh_tokens = false
      tokens = login(store)
      JWTSessions.rotate_refresh_tokens = true

      refreshed = refresh(store, tokens[:refresh])

      assert_equal 1, decode(refreshed[:refresh])["refresh_version"]
      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
    end
  end

  def test_rejected_by_the_block_keeps_the_refresh_token
    each_store do |store|
      tokens = login(store, access_exp: 3600)

      assert_raises JWTSessions::Errors::Unauthorized do
        JWTSessions::Session.new(payload: PAYLOAD, store: store).refresh(tokens[:refresh]) do
          raise JWTSessions::Errors::Unauthorized
        end
      end
      assert refresh(store, tokens[:refresh])[:refresh]
    end
  end

  def test_refresh_by_access_does_not_rotate_the_refresh_token
    each_store do |store|
      tokens = login(store, refresh_by_access_allowed: true)
      session = JWTSessions::Session.new(payload: decode(tokens[:access]), refresh_by_access_allowed: true, store: store)

      refute_includes session.refresh_by_access_payload.keys, :refresh
      assert refresh(store, tokens[:refresh])[:refresh]
    end
  end

  def test_rotated_refresh_token_is_rejected_after_rotation_is_turned_off
    each_store do |store|
      tokens = login(store)
      refreshed = refresh(store, tokens[:refresh])
      JWTSessions.rotate_refresh_tokens = false

      assert_raises(JWTSessions::Errors::Unauthorized) { refresh(store, tokens[:refresh]) }
      assert refresh(store, refreshed[:refresh])[:access]
    ensure
      JWTSessions.rotate_refresh_tokens = true
    end
  end

  def test_logout_with_a_rotated_refresh_token_is_rejected
    each_store do |store|
      tokens = login(store)
      refreshed = refresh(store, tokens[:refresh])

      assert_raises(JWTSessions::Errors::Unauthorized) do
        JWTSessions::Session.new(store: store).flush_by_token(tokens[:refresh])
      end
      assert refresh(store, refreshed[:refresh])[:refresh]
    end
  end

  def test_session_exists_with_a_rotated_refresh_token
    each_store do |store|
      tokens = login(store)
      refreshed = refresh(store, tokens[:refresh])

      refute JWTSessions::Session.new(store: store).session_exists?(tokens[:refresh], :refresh)
      assert JWTSessions::Session.new(store: store).session_exists?(refreshed[:refresh], :refresh)
    end
  end

  def test_refresh_payload_with_an_rv_claim
    each_store do |store|
      tokens = JWTSessions::Session.new(
        payload: PAYLOAD, refresh_payload: REFRESH_PAYLOAD.merge("rv" => 7), access_exp: -60, store: store
      ).login

      refreshed = refresh(store, tokens[:refresh])

      assert_equal 7, decode(refreshed[:refresh])["rv"]
      assert refresh(store, refreshed[:refresh])[:refresh]
    end
  end

  # refresh_version is a reserved claim: a value from the app is not taken into the refresh token
  def test_refresh_payload_with_a_refresh_version_claim
    each_store do |store|
      [{ "refresh_version" => 5 }, { refresh_version: 5 }].each do |app_claims|
        tokens = JWTSessions::Session.new(
          payload: PAYLOAD, refresh_payload: REFRESH_PAYLOAD.merge(app_claims), access_exp: -60, store: store
        ).login
        refute_includes decode(tokens[:refresh]).keys, "refresh_version", app_claims.inspect
        assert_equal "user", decode(tokens[:refresh])["role"]

        assert_equal 1, decode(refresh(store, tokens[:refresh])[:refresh])["refresh_version"], app_claims.inspect
      end
    end
  end

  def test_store_adapter_without_rotation
    store = JWTSessions::StoreAdapters.build_by_name(:memory)
    tokens = login(store)
    store.singleton_class.send(:undef_method, :rotate_refresh)

    assert_raises(JWTSessions::Errors::Malconfigured) { refresh(store, tokens[:refresh]) }
  end

  def test_grace_period_from_string
    JWTSessions.refresh_token_grace_period = "10"

    assert_equal 10, JWTSessions.refresh_token_grace_period
  end

  def test_error_on_invalid_grace_period
    [-1, 1.5, "-1", "1.5", "0x10", "many", nil].each do |grace_period|
      assert_raises(ArgumentError, grace_period.inspect) { JWTSessions.refresh_token_grace_period = grace_period }
    end
  end

  private

  def each_store
    [JWTSessions::StoreAdapters.build_by_name(:memory), JWTSessions::StoreAdapters::RedisStoreAdapter.new].each do |store|
      yield store
    ensure
      JWTSessions::Session.flush_all(store)
    end
  end

  def login(store, access_exp: -60, refresh_by_access_allowed: false)
    JWTSessions::Session.new(
      payload: PAYLOAD,
      refresh_payload: REFRESH_PAYLOAD,
      access_exp: access_exp,
      refresh_by_access_allowed: refresh_by_access_allowed,
      store: store
    ).login
  end

  def refresh(store, refresh_token)
    JWTSessions::Session.new(payload: PAYLOAD, store: store).refresh(refresh_token)
  end

  def decode(token)
    JWTSessions::Token.decode!(token).first
  end
end
