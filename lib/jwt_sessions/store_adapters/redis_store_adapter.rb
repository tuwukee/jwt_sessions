# frozen_string_literal: true

module JWTSessions
  module StoreAdapters
    # Redis token store (the default). Options: redis_url or redis_host, redis_port, redis_db_name; token_prefix,
    # pool_size, scan_count, redis_client, and any redis-client option.
    class RedisStoreAdapter < AbstractStoreAdapter
      attr_reader :prefix, :storage

      REFRESH_KEYS = %i[csrf access_uid access_expiration expiration].freeze
      DEFAULT_POOL_SIZE = 5
      DEFAULT_SCAN_COUNT = 1000
      # Sets the value and its expiration together, so that a key is never left without a TTL.
      PERSIST_ACCESS_SCRIPT = <<~LUA
        redis.call("SET", KEYS[1], ARGV[1])
        return redis.call("EXPIREAT", KEYS[1], ARGV[2])
      LUA
      PERSIST_REFRESH_SCRIPT = <<~LUA
        redis.call("HSET", KEYS[1], "csrf", ARGV[1], "access_expiration", ARGV[2], "access_uid", ARGV[3], "expiration", ARGV[4])
        return redis.call("EXPIREAT", KEYS[1], ARGV[4])
      LUA
      # Updates a refresh token only while it exists, so that a refresh which
      # races a flush cannot write the flushed token back. With an expected access uid (ARGV[4]),
      # updates it only while it is linked to that access token, so that two refreshes cannot both succeed.
      UPDATE_REFRESH_SCRIPT = <<~LUA
        if redis.call("EXISTS", KEYS[1]) == 0 then
          return 0
        end
        if ARGV[4] ~= "" and redis.call("HGET", KEYS[1], "access_uid") ~= ARGV[4] then
          return 0
        end
        redis.call("HSET", KEYS[1], "csrf", ARGV[1], "access_expiration", ARGV[2], "access_uid", ARGV[3])
        return 1
      LUA

      # Checks the presented refresh token version (ARGV[1]) against the stored one and rotates it, or accepts the
      # previous version once within the grace period (ARGV[5] seconds), and links the new access token.
      ROTATE_REFRESH_SCRIPT = <<~LUA
        if redis.call("EXISTS", KEYS[1]) == 0 then
          return {"missing"}
        end
        local version = tonumber(redis.call("HGET", KEYS[1], "refresh_version") or "0")
        local presented = tonumber(ARGV[1])
        local grace_period = tonumber(ARGV[5])
        local now = tonumber(redis.call("TIME")[1])
        local status
        if presented == version then
          version = version + 1
          redis.call("HSET", KEYS[1], "refresh_version", version, "rotated_at", now, "grace_used", 0)
          status = "rotated"
        elseif grace_period > 0 and presented == version - 1
          and now - tonumber(redis.call("HGET", KEYS[1], "rotated_at") or "0") <= grace_period
          and redis.call("HGET", KEYS[1], "grace_used") ~= "1" then
          redis.call("HSET", KEYS[1], "grace_used", 1)
          status = "grace"
        else
          return {"stale"}
        end
        local previous_access_uid = redis.call("HGET", KEYS[1], "access_uid")
        redis.call("HSET", KEYS[1], "csrf", ARGV[2], "access_expiration", ARGV[3], "access_uid", ARGV[4])
        return {status, tostring(version), previous_access_uid}
      LUA

      def initialize(
        token_prefix: JWTSessions.token_prefix, redis_client: nil, scan_count: DEFAULT_SCAN_COUNT, **options
      )
        @prefix = token_prefix
        @scan_count = positive_integer(scan_count, "scan_count")

        if redis_client
          @storage = redis_client
        else
          begin
            require "redis-client"
            @storage = configure_redis_client(**options)
          rescue LoadError => e
            msg = "Could not load the 'redis-client' gem, please add it to your gemfile or " \
                  "configure a different adapter (e.g. JWTSessions.token_store = :memory)"
            raise e.class, msg, e.backtrace
          end
        end
      end

      def fetch_access(uid)
        csrf = storage.call("GET", access_key(uid))
        csrf.nil? ? {} : { csrf: csrf }
      end

      def persist_access(uid, csrf, expiration)
        storage.call("EVAL", PERSIST_ACCESS_SCRIPT, 1, access_key(uid), csrf, expiration)
      end

      def fetch_refresh(uid, namespace, first_match = false)
        key    = first_match ? first_refresh_key(uid) : full_refresh_key(uid, namespace)
        return {} if key.nil?

        *values, refresh_version = storage.call("HMGET", key, *REFRESH_KEYS, "refresh_version")
        return {} if values.any?(&:nil?)

        REFRESH_KEYS
          .zip(values).to_h
          .merge(refresh_version: refresh_version, namespace: first_match ? namespace_from_key(key) : namespace)
      end

      def persist_refresh(uid:, access_expiration:, access_uid:, csrf:, expiration:, namespace: nil)
        storage.call(
          "EVAL",
          PERSIST_REFRESH_SCRIPT,
          1,
          full_refresh_key(uid, namespace),
          csrf,
          access_expiration,
          access_uid,
          expiration
        )
      end

      def update_refresh(uid:, access_expiration:, access_uid:, csrf:, namespace: nil, expected_access_uid: nil)
        updated = storage.call(
          "EVAL",
          UPDATE_REFRESH_SCRIPT,
          1,
          full_refresh_key(uid, namespace),
          csrf,
          access_expiration,
          access_uid,
          expected_access_uid.to_s
        )
        updated == 1
      end

      # see AbstractStoreAdapter
      def rotate_refresh(uid:, namespace:, presented_version:, access_uid:, access_expiration:, csrf:, grace_period:)
        status, version, previous_access_uid = storage.call(
          "EVAL",
          ROTATE_REFRESH_SCRIPT,
          1,
          full_refresh_key(uid, namespace),
          presented_version,
          csrf,
          access_expiration,
          access_uid,
          grace_period
        )
        { status: status.to_sym, version: version&.to_i, previous_access_uid: previous_access_uid }
      end

      def all_refresh_tokens(namespace)
        namespace_pattern = namespace.to_s.empty? ? "*" : escape_pattern(namespace)
        keys_in_namespace = scan_keys(refresh_key_pattern(namespace_pattern, "*"))
        (keys_in_namespace || []).each_with_object({}) do |key, acc|
          uid = uid_from_key(key)
          # to be able to properly initialize namespaced tokens extract their namespaces
          # and pass down to fetch_refresh
          token_namespace = namespace.to_s.empty? ? namespace_from_key(key) : namespace
          token_attrs = fetch_refresh(uid, token_namespace)
          acc[uid] = token_attrs unless token_attrs.empty?
        end
      end

      def destroy_refresh(uid, namespace)
        key = full_refresh_key(uid, namespace)
        storage.call("DEL", key)
      end

      def destroy_access(uid)
        storage.call("DEL", access_key(uid))
      end

      private

      # an Integer, or a String with a decimal number (e.g. from ENV)
      def positive_integer(value, name)
        number = value.is_a?(String) ? Integer(value, 10, exception: false) : value
        return number if number.is_a?(Integer) && number.positive?

        raise ArgumentError, "#{name} must be a positive integer"
      end

      def configure_redis_client(redis_url: nil, redis_host: nil, redis_port: nil, redis_db_name: nil, **options)
        if redis_url && (redis_host || redis_port || redis_db_name)
          raise ArgumentError, "redis_url cannot be passed along with redis_host, redis_port or redis_db_name options"
        end

        redis_url ||= build_redis_url(
          redis_host: redis_host,
          redis_port: redis_port,
          redis_db_name: redis_db_name
        )
        pool_size = options.delete(:pool_size) || DEFAULT_POOL_SIZE
        RedisClient.
          config(**options.merge(url: redis_url)).
          new_pool(size: pool_size)
      end

      def build_redis_url(redis_host: nil, redis_port: nil, redis_db_name: nil)
        redis_db_name ||= JWTSessions.redis_db_name
        return join_redis_url(JWTSessions.redis_url, redis_db_name) if JWTSessions.redis_url

        redis_host ||= JWTSessions.redis_host
        redis_port ||= JWTSessions.redis_port

        redis_base_url = ENV["REDIS_URL"] || "redis://#{redis_host}:#{redis_port}"
        join_redis_url(redis_base_url, redis_db_name)
      end

      # A trailing slash would make URI.join append the db name to the path instead of replacing it.
      def join_redis_url(base_url, redis_db_name)
        URI.join(without_trailing_slashes(base_url), redis_db_name).to_s
      end

      # Without a regex, which takes quadratic time on a long run of slashes with Ruby < 3.2
      def without_trailing_slashes(url)
        length = url.length
        length -= 1 while length.positive? && url[length - 1] == "/"
        url[0, length]
      end

      def full_refresh_key(uid, namespace)
        "#{prefix}_#{namespace}_refresh_#{uid}"
      end

      def first_refresh_key(uid)
        # a session without a namespace is found by its key, without scanning the database
        key = full_refresh_key(uid, nil)
        return key if storage.call("EXISTS", key) == 1

        scan_keys(refresh_key_pattern("*", escape_pattern(uid)), first_match: true).first
      end

      def refresh_key_pattern(namespace_pattern, uid_pattern)
        "#{escape_pattern(prefix)}_#{namespace_pattern}_refresh_#{uid_pattern}"
      end

      def escape_pattern(value)
        value.to_s.gsub(/[*?\[\]\\]/) { |char| "\\#{char}" }
      end

      def access_key(uid)
        "#{prefix}_access_#{uid}"
      end

      def uid_from_key(key)
        key.split("_").last
      end

      def namespace_from_key(key)
        ns_regexp.match(key)&.[](:namespace)
      end

      def ns_regexp
        @ns_regexp ||= Regexp.new("#{Regexp.escape(prefix)}_(?<namespace>.+)_refresh")
      end

      def scan_keys(key_pattern, first_match: false)
        cursor = 0
        all_keys = []

        loop do
          cursor, keys = storage.call("SCAN", cursor, match: key_pattern, count: @scan_count)
          all_keys |= keys

          break if cursor == "0" || (first_match && all_keys.any?)
        end

        all_keys
      end
    end
  end
end
