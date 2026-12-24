# frozen_string_literal: true

module JWTSessions
  module StoreAdapters
    # In-process token store, for development, tests and single-process apps.
    class MemoryStoreAdapter < AbstractStoreAdapter
      attr_reader :storage

      def initialize(**options)
        raise ArgumentError, "Memory store doesn't support any options" if options.any?
        @update_lock = Mutex.new
        @storage = Hash.new do |h, k|
          h[k] = Hash.new { |hh, kk| hh[kk] = {} }
        end
      end

      def fetch_access(uid)
        access_token = value_if_not_expired(uid, "access", "")
        access_token.empty? ? {} : { csrf: access_token[:csrf] }
      end

      def persist_access(uid, csrf, expiration)
        access_token = { csrf: csrf, expiration: expiration }
        storage[""]["access"].store(uid, access_token)
      end

      def fetch_refresh(uid, namespace, first_match = false)
        if first_match
          storage.keys.each do |namespace_key|
            val = value_if_not_expired(uid, "refresh", namespace_key)
            return val.merge(namespace: namespace_key.empty? ? nil : namespace_key) unless val.empty?
          end
          {}
        else
          value_if_not_expired(uid, "refresh", namespace.to_s)
        end
      end

      def persist_refresh(uid:, access_expiration:, access_uid:, csrf:, expiration:, namespace: "")
        update_refresh_fields(
          uid,
          namespace.to_s,
          csrf: csrf,
          access_expiration: access_expiration,
          access_uid: access_uid,
          expiration: expiration
        )
      end

      # the check and the update happen under a lock, so that concurrent refreshes cannot both succeed
      def update_refresh(uid:, access_expiration:, access_uid:, csrf:, namespace: "", expected_access_uid: nil)
        @update_lock.synchronize do
          current = value_if_not_expired(uid, "refresh", namespace.to_s)
          return false if current.empty?
          return false if expected_access_uid && current[:access_uid].to_s != expected_access_uid.to_s

          update_refresh_fields(
            uid,
            namespace.to_s,
            csrf: csrf,
            access_expiration: access_expiration,
            access_uid: access_uid
          )
          true
        end
      end

      # see AbstractStoreAdapter: checks the presented refresh token version and updates the token under the lock
      def rotate_refresh(uid:, namespace:, presented_version:, access_uid:, access_expiration:, csrf:, grace_period:)
        @update_lock.synchronize do
          current = value_if_not_expired(uid, "refresh", namespace.to_s)
          return { status: :missing } if current.empty?

          version = current[:refresh_version].to_i
          now = Time.now.to_i
          if presented_version == version
            version += 1
            fields = { refresh_version: version, rotated_at: now, grace_used: false }
            status = :rotated
          elsif grace_period.positive? && presented_version == version - 1 &&
                now - current[:rotated_at].to_i <= grace_period && !current[:grace_used]
            fields = { grace_used: true }
            status = :grace
          else
            return { status: :stale }
          end

          previous_access_uid = current[:access_uid]
          update_refresh_fields(
            uid,
            namespace.to_s,
            fields.merge(csrf: csrf, access_expiration: access_expiration, access_uid: access_uid)
          )
          { status: status, version: version, previous_access_uid: previous_access_uid }
        end
      end

      def all_refresh_tokens(namespace)
        namespace_keys = namespace.nil? ? storage.keys : [namespace]

        namespace_keys.each_with_object({}) do |namespace_key, acc|
          select_keys(storage[namespace_key]["refresh"], namespace_key, acc)
        end
      end

      def destroy_refresh(uid, namespace)
        storage[namespace.to_s]["refresh"].delete(uid)
      end

      def destroy_access(uid)
        storage[""]["access"].delete(uid)
      end

      private

      def value_if_not_expired(key, token_type, namespace)
        storage[namespace][token_type].reject! { |_, value| value[:expiration] && value[:expiration] < Time.now.to_i }
        storage[namespace][token_type][key] || {}
      end

      def update_refresh_fields(key, namespace, fields)
        updated_refresh = value_if_not_expired(key, "refresh", namespace).merge(fields)
        storage[namespace]["refresh"].store(key, updated_refresh)
      end

      # returns the namespace along with the token attributes, the same way the Redis adapter does,
      # so that a token found across all namespaces can be destroyed or updated in its own namespace
      def select_keys(keys_hash, namespace_key, acc)
        keys_hash.keys.each do |uid|
          value = keys_hash[uid]
          if value[:expiration] && value[:expiration] < Time.now.to_i
            keys_hash.delete(uid)
          else
            acc[uid] = value.merge(namespace: namespace_key.empty? ? nil : namespace_key)
          end
        end

        acc
      end
    end
  end
end
