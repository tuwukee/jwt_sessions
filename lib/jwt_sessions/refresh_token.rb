# frozen_string_literal: true

module JWTSessions
  class RefreshToken
    # the claim with the version of a refresh token, see JWTSessions.rotate_refresh_tokens
    VERSION_CLAIM = "refresh_version"

    attr_reader :expiration, :uid, :token, :csrf, :access_uid, :access_expiration, :store, :namespace, :version

    def initialize(csrf,
                   access_uid,
                   access_expiration,
                   store,
                   options = {})
      @csrf              = csrf
      @access_uid        = access_uid
      @access_expiration = access_expiration
      @store             = store
      @uid               = options.fetch(:uid, nil) || SecureRandom.uuid
      @expiration        = options.fetch(:expiration, nil) || JWTSessions.refresh_expiration
      @namespace         = options.fetch(:namespace, nil)
      @version           = options.fetch(:version, 0)
      claims             = options.fetch(:payload, {}).reject { |key, _| key.to_s == VERSION_CLAIM }
      @token             = Token.encode(claims.merge("uid" => uid, "exp" => expiration.to_i))
    end

    class << self
      def create(csrf, access_uid, access_expiration, store, payload, namespace, expiration = JWTSessions.refresh_expiration)
        inst = new(
          csrf,
          access_uid,
          access_expiration,
          store,
          payload: payload,
          namespace: namespace,
          expiration: expiration
        )
        inst.send(:persist_in_store)
        inst
      end

      def all(namespace, store)
        tokens = store.all_refresh_tokens(namespace)
        tokens.map do |uid, token_attrs|
          build_with_token_attrs(store, uid, token_attrs, namespace)
        end
      end

      # first_match should be set to true when
      # we need to search through the all namespaces
      def find(uid, store, namespace = nil, first_match: false)
        token_attrs = store.fetch_refresh(uid, namespace, first_match)
        raise Errors::Unauthorized, "Refresh token not found" if token_attrs.empty?
        build_with_token_attrs(store, uid, token_attrs, namespace)
      end

      def destroy(uid, store, namespace)
        store.destroy_refresh(uid, namespace)
      end

      private

      def build_with_token_attrs(store, uid, token_attrs, namespace)
        new(
          token_attrs[:csrf],
          token_attrs[:access_uid],
          token_attrs[:access_expiration],
          store,
          namespace: token_attrs[:namespace] || namespace,
          payload: {},
          uid: uid,
          expiration: token_attrs[:expiration],
          version: token_attrs[:refresh_version].to_i
        )
      end
    end

    # With expected_access_uid, the refresh token is updated only if it is still linked to that access token
    def update(access_uid, access_expiration, csrf, expected_access_uid: nil)
      @csrf              = csrf
      @access_uid        = access_uid
      @access_expiration = access_expiration
      fields = {
        uid: uid, access_expiration: access_expiration, access_uid: access_uid, csrf: csrf, namespace: namespace
      }
      return store.update_refresh(**fields) unless expected_access_uid

      begin
        store.update_refresh(**fields, expected_access_uid: expected_access_uid)
      rescue ArgumentError => e
        # store adapters written for earlier versions do not accept expected_access_uid
        raise unless e.message.include?("expected_access_uid")

        store.update_refresh(**fields)
      end
    end

    def destroy
      store.destroy_refresh(uid, namespace)
    end

    private

    def persist_in_store
      store.persist_refresh(
        uid: uid,
        access_expiration: access_expiration,
        access_uid: access_uid,
        csrf: csrf,
        expiration: expiration,
        namespace: namespace
      )
    end
  end
end
