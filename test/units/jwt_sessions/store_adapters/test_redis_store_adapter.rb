# frozen_string_literal: true

require "minitest/autorun"
require "jwt_sessions"
require "redis-client"
require "securerandom"

class TestRedisStoreAdapter < Minitest::Test
  # Records the Redis commands sent through it, and their replies
  class CommandRecorder
    attr_reader :commands, :calls

    def initialize(client)
      @client = client
      @commands = []
      @calls = []
    end

    def call(*args, **kwargs)
      @commands << args.first.to_s.upcase
      @client.call(*args, **kwargs).tap { |reply| @calls << [args, kwargs, reply] }
    end

    def scans
      @calls.select { |args, _, _| args.first.to_s.upcase == "SCAN" }
    end
  end

  def teardown
    JWTSessions.remove_instance_variable(:@redis_host) if JWTSessions.instance_variable_defined?(:@redis_host)
    JWTSessions.remove_instance_variable(:@redis_port) if JWTSessions.instance_variable_defined?(:@redis_port)
    JWTSessions.remove_instance_variable(:@redis_db_name) if JWTSessions.instance_variable_defined?(:@redis_db_name)
    JWTSessions.remove_instance_variable(:@redis_url) if JWTSessions.instance_variable_defined?(:@redis_url)
  end

  def test_update_refresh
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "update_refresh"
    )

    assert store.update_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf2",
      namespace: "update_refresh"
    )
    assert_equal "csrf2", store.fetch_refresh("uid", "update_refresh")[:csrf]
  ensure
    store.destroy_refresh("uid", "update_refresh")
  end

  def test_update_refresh_after_destroy
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "update_refresh_after_destroy"
    )
    store.destroy_refresh("uid", "update_refresh_after_destroy")

    refute store.update_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf2",
      namespace: "update_refresh_after_destroy"
    )
    assert_empty store.storage.call("KEYS", "#{store.prefix}_update_refresh_after_destroy_*")
  ensure
    store.destroy_refresh("uid", "update_refresh_after_destroy")
  end

  def test_persist_refresh
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expiration = Time.now.to_i + 10
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "persist_refresh"
    )

    assert_equal "csrf", store.fetch_refresh("uid", "persist_refresh")[:csrf]
    ttl = store.storage.call("TTL", "jwt__persist_refresh_refresh_uid")
    assert_operator ttl, :>, 0
    assert_operator ttl, :<=, 10
  ensure
    store.destroy_refresh("uid", "persist_refresh")
  end

  def test_fetch_refresh_first_match_returns_namespace
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "first_match"
    )

    assert_equal "first_match", store.fetch_refresh("uid", nil, true)[:namespace]
    assert_equal({}, store.fetch_refresh("missing_uid", nil, true))
  ensure
    store.destroy_refresh("uid", "first_match")
  end

  def test_all_refresh_tokens_with_wildcards_in_namespace
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expiration = Time.now.to_i + 3600
    { "uid1" => "user_1", "uid2" => "user_*" }.each do |uid, namespace|
      store.persist_refresh(
        uid: uid,
        access_expiration: expiration,
        access_uid: "access_uid",
        csrf: "csrf",
        expiration: expiration,
        namespace: namespace
      )
    end

    assert_equal ["uid2"], store.all_refresh_tokens("user_*").keys
  ensure
    store.destroy_refresh("uid1", "user_1")
    store.destroy_refresh("uid2", "user_*")
  end

  def test_error_on_mixed_redis_options
    assert_raises ArgumentError do
      JWTSessions::StoreAdapters::RedisStoreAdapter.new(
        redis_url: "redis://127.0.0.1:6379/0",
        redis_port: "8082"
      )
    end
  end

  def test_support_of_extra_options
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new(
      redis_url: "redis://127.0.0.1:6379",
      ssl_params: { verify_mode: OpenSSL::SSL::VERIFY_NONE },
      timeout: 8
    )
    config = adapter.storage.config

    assert_equal 8, config.instance_variable_get(:@connect_timeout)
    assert_equal 0, config.instance_variable_get(:@ssl_params)[:verify_mode]
  end

  def test_default_url
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new

    assert_equal "redis://127.0.0.1:6379", adapter.storage.config.server_url
  end

  def test_url_with_env_var
    ENV["REDIS_URL"] = "redis://locallol:2018/"
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://locallol:2018", adapter.storage.config.server_url

    ENV.delete("REDIS_URL")
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://127.0.0.1:6379", adapter.storage.config.server_url
  end

  def test_url_with_trailing_slash_after_db
    ENV["REDIS_URL"] = "redis://locallol:2018/1/"
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://locallol:2018", adapter.storage.config.server_url

    JWTSessions.redis_url = "redis://127.0.0.2:6323/1/"
    JWTSessions.redis_db_name = "2"
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://127.0.0.2:6323/2", adapter.storage.config.server_url
  ensure
    ENV.delete("REDIS_URL")
  end

  def test_url_with_several_trailing_slashes_after_db
    JWTSessions.redis_url = "redis://127.0.0.2:6323/1///"
    JWTSessions.redis_db_name = "2"
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://127.0.0.2:6323/2", adapter.storage.config.server_url
  end

  # removing the trailing slashes takes linear time, also for long runs of slashes
  def test_url_with_many_slashes_is_joined_in_linear_time
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_client: Object.new)
    ["redis://127.0.0.2:6323#{"/" * 500_000}", "redis://127.0.0.2:6323/#{"/" * 500_000}x"].each do |url|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      adapter.send(:join_redis_url, url, "2")
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1, url[0, 40]
    end
  end

  def test_configuration_via_host_port_and_db
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new(
      redis_host: "127.0.0.2",
      redis_port: "6372",
      redis_db_name: "2"
    )
    assert_equal "redis://127.0.0.2:6372/2", adapter.storage.config.server_url
  end

  def test_configuration_via_host_port_and_db_in_module
    JWTSessions.redis_host = "127.0.0.2"
    JWTSessions.redis_port = "6372"
    JWTSessions.redis_db_name = "2"

    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://127.0.0.2:6372/2", adapter.storage.config.server_url
  end

  def test_configuration_via_redis_url
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_url: "redis://127.0.0.2:6322")
    assert_equal "redis://127.0.0.2:6322", adapter.storage.config.server_url
  end

  def test_configuration_via_redis_url_in_module
    JWTSessions.redis_url = "redis://127.0.0.2:6323"
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal "redis://127.0.0.2:6323", adapter.storage.config.server_url
  end

  def test_configuration_via_redis_client
    client = Object.new
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_client: client)
    assert_equal client, adapter.storage
  end

  def test_redis_pool_size
    default_adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    assert_equal 5, default_adapter.storage.instance_variable_get(:@pool).size

    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new(pool_size: 10)
    assert_equal 10, adapter.storage.instance_variable_get(:@pool).size
  end

  def test_persist_access
    adapter = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expire_at = Time.now.to_i + 10
    adapter.persist_access("test_access_token_exp", "test_csrf", expire_at)
    ttl = adapter.storage.call("TTL", "jwt__access_test_access_token_exp")
    assert_operator ttl, :<=, 10
    adapter.storage.call("DEL", "jwt__access_test_access_token_exp")
  end

  def test_all_refresh_tokens_report_their_namespace
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "all_namespaces"
    )

    assert_equal "all_namespaces", store.all_refresh_tokens(nil).fetch("uid")[:namespace]
  ensure
    store.destroy_refresh("uid", "all_namespaces")
  end

  def test_fetch_refresh_first_match_without_namespace_does_not_scan
    client = CommandRecorder.new(RedisClient.new)
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_client: client)
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: "uid",
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration
    )
    client.commands.clear

    assert_equal "access_uid", store.fetch_refresh("uid", nil, true)[:access_uid]
    assert_nil store.fetch_refresh("uid", nil, true)[:namespace]
    refute_includes client.commands, "SCAN"
  ensure
    store&.destroy_refresh("uid", nil)
  end

  def test_fetch_refresh_first_match_stops_scanning_at_the_first_match
    uid = SecureRandom.uuid
    client = CommandRecorder.new(RedisClient.new)
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_client: client, scan_count: 10)
    client.call("MSET", *(1..500).flat_map { |i| ["jwt_filler_#{i}", "x"] })
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: uid,
      access_expiration: expiration,
      access_uid: "access_uid",
      csrf: "csrf",
      expiration: expiration,
      namespace: "stop_early"
    )
    client.calls.clear

    assert_equal "access_uid", store.fetch_refresh(uid, nil, true)[:access_uid]
    replies = client.scans.map { |_, _, (_cursor, keys)| keys }
    assert_equal ["jwt__stop_early_refresh_#{uid}"], replies.last
    assert replies[0...-1].all?(&:empty?)
  ensure
    store&.destroy_refresh(uid, "stop_early")
    RedisClient.new.call("DEL", *(1..500).map { |i| "jwt_filler_#{i}" })
  end

  def test_scan_count
    [5000, "5000"].each do |scan_count|
      client = CommandRecorder.new(RedisClient.new)
      store = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_client: client, scan_count: scan_count)

      store.all_refresh_tokens(nil)

      assert client.scans.any?, scan_count.inspect
      assert client.scans.all? { |_, kwargs, _| kwargs[:count] == 5000 }, scan_count.inspect
    end
  end

  def test_default_scan_count
    client = CommandRecorder.new(RedisClient.new)
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new(redis_client: client)

    store.all_refresh_tokens(nil)

    assert client.scans.all? { |_, kwargs, _| kwargs[:count] == 1000 }
  end

  def test_error_on_invalid_scan_count
    [0, -1, 1.5, "0", "1.5", "0x10", "many", nil].each do |scan_count|
      assert_raises ArgumentError, scan_count.inspect do
        JWTSessions::StoreAdapters::RedisStoreAdapter.new(scan_count: scan_count)
      end
    end
  end

  def test_update_refresh_with_expected_access_uid
    store = JWTSessions::StoreAdapters::RedisStoreAdapter.new
    uid = SecureRandom.uuid
    expiration = Time.now.to_i + 3600
    store.persist_refresh(
      uid: uid, access_expiration: expiration, access_uid: "access_uid", csrf: "csrf", expiration: expiration
    )
    fields = { uid: uid, access_expiration: expiration, access_uid: "new_access_uid", csrf: "csrf2" }

    refute store.update_refresh(**fields, expected_access_uid: "other_access_uid")
    assert_equal "access_uid", store.fetch_refresh(uid, nil)[:access_uid]

    assert store.update_refresh(**fields, expected_access_uid: "access_uid")
    assert_equal "new_access_uid", store.fetch_refresh(uid, nil)[:access_uid]
  ensure
    store&.destroy_refresh(uid, nil)
  end
end
