# frozen_string_literal: true

module JWTSessions
  module StoreAdapters
    # The interface of token stores. Subclass it for a custom store and set it with JWTSessions.token_store.
    class AbstractStoreAdapter
      def fetch_access(_uid)
        raise NotImplementedError
      end

      def persist_access(_uid, _csrf, _expiration)
        raise NotImplementedError
      end

      # Set first_match to true to look up through all namespaces
      def fetch_refresh(_uid, _namespace, _first_match)
        raise NotImplementedError
      end

      def persist_refresh(_uid:, _access_expiration:, _access_uid:, _csrf:, _expiration:, _namespace:)
        raise NotImplementedError
      end

      # Return false when the refresh token no longer exists. A refresh then
      # fails instead of writing back a token that a flush has just removed.
      # When expected_access_uid is given, also return false (and do not update) unless the stored
      # access_uid equals it, atomically, so that two concurrent refreshes cannot both succeed.
      def update_refresh(_uid:, _access_expiration:, _access_uid:, _csrf:, _namespace:, _expected_access_uid: nil)
        raise NotImplementedError
      end

      # Optional, needed for JWTSessions.rotate_refresh_tokens:
      #   rotate_refresh(uid:, namespace:, presented_version:, access_uid:, access_expiration:, csrf:, grace_period:)
      # Atomically checks presented_version against the stored version (0 if none) and, if it is valid, bumps the
      # version and stores the new access_uid, access_expiration and csrf.
      # Returns { status: :rotated | :grace | :stale | :missing, version:, previous_access_uid: }.

      def all_refresh_tokens(_namespace)
        raise NotImplementedError
      end

      def destroy_refresh(_uid, _namespace)
        raise NotImplementedError
      end

      def destroy_access(_uid)
        raise NotImplementedError
      end
    end
  end
end
