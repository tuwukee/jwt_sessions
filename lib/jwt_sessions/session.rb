# frozen_string_literal: true

module JWTSessions
  # A session: a pair of access and refresh tokens, stored in the token store.
  #
  # @example
  #   session = JWTSessions::Session.new(payload: { user_id: 1 }, refresh_payload: { user_id: 1 })
  #   tokens  = session.login # => { csrf:, access:, access_expires_at:, refresh:, refresh_expires_at: }
  class Session
    REFRESH_VERSION_CLAIM = RefreshToken::VERSION_CLAIM

    attr_reader :access_token,
                :refresh_token,
                :csrf_token

    attr_accessor :payload,
                  :store,
                  :refresh_payload,
                  :namespace,
                  :refresh_by_access_allowed

    # @param options [Hash]
    # @option options [Hash] :payload access token payload
    # @option options [Hash] :refresh_payload refresh token payload, empty by default
    # @option options [String] :namespace groups sessions, e.g. to flush all sessions of a user
    # @option options [Boolean] :refresh_by_access_allowed allows refresh by access, false by default
    # @option options [Integer] :access_exp access token expiration in seconds, instead of access_exp_time
    # @option options [Integer] :refresh_exp refresh token expiration in seconds, instead of refresh_exp_time
    # @option options [Hash] :access_claims JWT claims to verify in access tokens
    # @option options [Hash] :refresh_claims JWT claims to verify in refresh tokens
    # @option options [StoreAdapters::AbstractStoreAdapter] :store JWTSessions.token_store by default
    def initialize(options = {})
      @store                     = options.fetch(:store, JWTSessions.token_store)
      @refresh_payload           = options.fetch(:refresh_payload, {})
      @payload                   = options.fetch(:payload, {})
      @access_claims             = options.fetch(:access_claims, {})
      @refresh_claims            = options.fetch(:refresh_claims, {})
      @namespace                 = options.fetch(:namespace, nil)
      @refresh_by_access_allowed = options.fetch(:refresh_by_access_allowed, false)
      @_access_exp               = options.fetch(:access_exp, nil)
      @_refresh_exp              = options.fetch(:refresh_exp, nil)
    end

    # Creates a session.
    # @return [Hash] :csrf, :access, :access_expires_at, :refresh, :refresh_expires_at
    def login
      create_csrf_token
      create_access_token
      create_refresh_token

      tokens_hash
    end

    # @param token [String] access or refresh token
    # @param csrf_token [String] CSRF token from the request
    # @param token_type [Symbol] :access or :refresh
    # @return [Boolean]
    # @raise [Errors::Unauthorized] if the session doesn't exist
    def valid_csrf?(token, csrf_token, token_type = :access)
      send(:"valid_#{token_type}_csrf?", token, csrf_token)
    end

    # @param token [String] access or refresh token
    # @param token_type [Symbol] :access or :refresh
    # @return [Boolean] false for invalid, flushed or already used tokens
    def session_exists?(token, token_type = :access)
      send(:"#{token_type}_token_data", token, true)
      true
    rescue Errors::Unauthorized
      false
    end

    # @param access_token [String]
    # @return [String] a newly masked CSRF token of the session
    def masked_csrf(access_token)
      csrf(access_token).token
    end

    # Issues a new access token (and a new refresh token with JWTSessions.rotate_refresh_tokens).
    # @param refresh_token [String]
    # @yield [refresh_uid, access_expiration] if the access token is not expired yet; raise to reject the refresh
    # @return [Hash] :csrf, :access, :access_expires_at (and :refresh, :refresh_expires_at with rotation)
    # @raise [Errors::Unauthorized] if the refresh token is invalid, flushed or already used
    def refresh(refresh_token, &block)
      refresh_token_data(refresh_token)
      return rotate_refresh_token(&block) if JWTSessions.rotate_refresh_tokens

      refresh_by_uid(&block)
    end

    # Issues a new access token for the payload of the latest access token (refresh_by_access_allowed sessions).
    # @yield [refresh_uid, access_expiration] if the access token is not expired yet or already used for a refresh;
    #   raise to reject the refresh. Without a block, an already used access token is rejected.
    # @return [Hash] :csrf, :access, :access_expires_at
    # @raise [Errors::Unauthorized] if the access token was already used or the session was flushed
    # @raise [Errors::InvalidPayload] if the payload has no ruid
    def refresh_by_access_payload(&block)
      raise Errors::InvalidPayload if payload.nil?
      ruid = retrieve_val_from(payload, :access, "ruid", "refresh uid")
      retrieve_refresh_token(ruid)

      expected_access_uid = check_access_uid_within_refresh_token(&block)

      refresh_by_uid(expected_access_uid: expected_access_uid, &block)
    end

    # Flushes the session of the access token payload. An access token which was already used for a refresh cannot
    # log out, unless the session has no linked access token (after flush_namespaced_access_tokens).
    # @raise [Errors::Unauthorized] if the access token was already used or the session doesn't exist
    def flush_by_access_payload
      raise Errors::InvalidPayload if payload.nil?
      ruid = retrieve_val_from(payload, :access, "ruid", "refresh uid")
      uid  = retrieve_val_from(payload, :access, "uid", "access uid")
      refresh_token = retrieve_refresh_token(ruid)
      unless linked_access_uid?(refresh_token, uid) || refresh_token.access_uid.to_s == "0"
        raise Errors::Unauthorized, "Access token was already used for a refresh"
      end

      flush_by_uid(ruid)
    end

    # Flushes the session of the refresh token.
    # @param token [String] refresh token
    # @raise [Errors::Unauthorized] if the refresh token is invalid, flushed or already used
    def flush_by_token(token)
      refresh_token_data(token)
      flush_by_uid(@_refresh.uid)
    end

    # Flushes the session by the uid of its refresh token.
    # @param uid [String]
    # @raise [Errors::Unauthorized] if the session doesn't exist
    def flush_by_uid(uid)
      token = retrieve_refresh_token(uid)

      AccessToken.destroy(token.access_uid, store)
      token.destroy
    end

    # Flushes the access tokens of the namespace and keeps the refresh tokens: the sessions can be refreshed only with
    # their refresh tokens afterwards.
    # @return [Integer] number of sessions
    def flush_namespaced_access_tokens
      return 0 unless namespace
      tokens = RefreshToken.all(namespace, store)
      tokens.each do |token|
        AccessToken.destroy(token.access_uid, store)
        # unlink refresh token from the current access token: the session can be refreshed only with its refresh token
        token.update(0, 0, token.csrf)
      end.count
    end

    # Flushes all sessions of the namespace.
    # @return [Integer] number of flushed sessions
    def flush_namespaced
      return 0 unless namespace
      tokens = RefreshToken.all(namespace, store)
      tokens.each do |token|
        AccessToken.destroy(token.access_uid, store)
        token.destroy
      end.count
    end

    # Flushes all sessions.
    # @return [Integer] number of flushed sessions
    def self.flush_all(store = JWTSessions.token_store)
      tokens = RefreshToken.all(nil, store)
      tokens.each do |token|
        AccessToken.destroy(token.access_uid, store)
        token.destroy
      end.count
    end

    # @param external_csrf_token [String] CSRF token from the request
    # @param external_payload [Hash] access token payload
    # @return [Boolean] true if the access token is the latest one of its session and the CSRF token matches
    def valid_access_request?(external_csrf_token, external_payload)
      refresh_token = linked_refresh_token(external_payload)
      return false unless refresh_token

      CSRFToken.new(refresh_token.csrf).valid_authenticity_token?(external_csrf_token)
    end

    private

    def valid_access_csrf?(access_token, csrf_token)
      csrf(access_token).valid_authenticity_token?(csrf_token)
    end

    def valid_refresh_csrf?(refresh_token, csrf_token)
      refresh_csrf(refresh_token).valid_authenticity_token?(csrf_token)
    end

    def refresh_by_uid(expected_access_uid: nil, &block)
      check_refresh_on_time(&block) if block_given?
      AccessToken.destroy(@_refresh.access_uid, store)
      issue_tokens_after_refresh(expected_access_uid)
    end

    def csrf(access_token)
      token_data = access_token_data(access_token)
      CSRFToken.new(token_data[:csrf])
    end

    def refresh_csrf(refresh_token)
      refresh_token_instance = refresh_token_data(refresh_token, true)
      CSRFToken.new(refresh_token_instance.csrf)
    end

    def access_token_data(token, _first_match = false)
      uid = token_uid(token, :access, @access_claims)
      data = store.fetch_access(uid)
      raise Errors::Unauthorized, "Access token not found" if data.empty?
      data
    end

    def refresh_token_data(token, first_match = false)
      @_refresh_token_payload = token_payload(token, :refresh, @refresh_claims)
      retrieve_refresh_token(@_refresh_token_payload["uid"], first_match: first_match).tap do
        check_refresh_version(@_refresh_token_payload)
      end
    end

    # A refresh token behind the session's version was replaced by a rotation, also when the rotation was turned off
    # since. Within the grace period the previous version passes, for the rotation to decide.
    def check_refresh_version(refresh_token_payload)
      oldest = @_refresh.version
      oldest -= 1 if JWTSessions.rotate_refresh_tokens && JWTSessions.refresh_token_grace_period.positive?
      return if refresh_token_payload.fetch(REFRESH_VERSION_CLAIM, 0).to_i >= oldest

      flush_reused_refresh_token if JWTSessions.rotate_refresh_tokens
      raise Errors::Unauthorized, "Refresh token was already used"
    end

    # Flushes the session of the found refresh token (in its own namespace) if a reuse should flush it
    def flush_reused_refresh_token
      return unless JWTSessions.flush_on_refresh_token_reuse

      AccessToken.destroy(@_refresh.access_uid, store)
      @_refresh.destroy
    end

    def token_uid(token, type, claims)
      token_payload(token, type, claims)["uid"]
    end

    def token_payload(token, type, claims)
      payload = JWTSessions::Token.decode(token, claims).first
      if payload.fetch("uid", nil).nil?
        message = "#{type.to_s.capitalize} token payload does not contain token uid"
        raise Errors::InvalidPayload, message
      end
      payload
    end

    def retrieve_val_from(token_payload, type, val_key, val_name)
      val = token_payload.fetch(val_key, nil)
      if val.nil?
        message = "#{type.to_s.capitalize} token payload does not contain #{val_name}"
        raise Errors::InvalidPayload, message
      end
      val
    end

    def retrieve_refresh_token(uid, first_match: false)
      @_refresh = RefreshToken.find(uid, store, namespace, first_match: first_match)
    end

    def tokens_hash
      {
        csrf: csrf_token,
        access: access_token,
        access_expires_at: Time.at(@_access.expiration.to_i),
        refresh: refresh_token,
        refresh_expires_at: Time.at(@_refresh.expiration.to_i)
      }
    end

    def refresh_tokens_hash
      {
        csrf: csrf_token,
        access: access_token,
        access_expires_at: Time.at(@_access.expiration.to_i)
      }
    end

    def check_refresh_on_time
      expiration = @_refresh.access_expiration
      return if expiration.size.zero?
      yield @_refresh.uid, expiration if expiration.to_i > Time.now.to_i
    end

    # Returns the access uid the refresh token is linked to, if it is the given access token, so that the new tokens
    # are written only if no other refresh happens meanwhile. An access token which was already used for a refresh
    # is rejected, unless a block is given to handle it.
    def check_access_uid_within_refresh_token
      uid = retrieve_val_from(payload, :access, "uid", "access uid")
      return @_refresh.access_uid.to_s if linked_access_uid?(@_refresh, uid)
      raise Errors::Unauthorized, "Access token was already used for a refresh" unless block_given?

      yield @_refresh.uid, @_refresh.access_expiration
      nil
    end

    # The refresh token of a session whose access token is the given one, nil otherwise
    def linked_refresh_token(external_payload)
      ruid = retrieve_val_from(external_payload, :access, "ruid", "refresh uid")
      uid  = retrieve_val_from(external_payload, :access, "uid", "access uid")

      refresh_token = RefreshToken.find(ruid, store, first_match: true)
      refresh_token if linked_access_uid?(refresh_token, uid)
    end

    # an access uid of "0" (after flush_namespaced_access_tokens) matches no access token
    def linked_access_uid?(refresh_token, uid)
      refresh_token.access_uid.to_s == uid.to_s
    end

    # Issues a new access token and a new version of the refresh token. The presented version has to be the current
    # one (or the previous one, within the grace period); the store checks and updates it in one step.
    def rotate_refresh_token(&block)
      unless store.respond_to?(:rotate_refresh)
        raise Errors::Malconfigured, "the token store does not support refresh token rotation"
      end

      claims = @_refresh_token_payload
      check_refresh_on_time(&block) if block_given?
      create_csrf_token
      create_access_token

      result = store.rotate_refresh(
        uid: @_refresh.uid,
        namespace: @_refresh.namespace,
        presented_version: claims.fetch(REFRESH_VERSION_CLAIM, 0).to_i,
        access_uid: @_access.uid,
        access_expiration: @_access.expiration,
        csrf: @_csrf.encoded,
        grace_period: JWTSessions.refresh_token_grace_period
      )
      reject_refresh_rotation(result[:status]) unless %i[rotated grace].include?(result[:status])

      AccessToken.destroy(result[:previous_access_uid], store) if result[:previous_access_uid]
      @refresh_token = Token.encode(claims.merge(REFRESH_VERSION_CLAIM => result[:version]))
      link_access_to_refresh
      refresh_tokens_hash.merge(refresh: @refresh_token, refresh_expires_at: Time.at(claims["exp"].to_i))
    end

    def reject_refresh_rotation(status)
      AccessToken.destroy(@_access.uid, store)
      raise Errors::Unauthorized, "Refresh token not found" if status == :missing

      flush_reused_refresh_token
      raise Errors::Unauthorized, "Refresh token was already used"
    end

    def issue_tokens_after_refresh(expected_access_uid = nil)
      create_csrf_token
      create_access_token
      update_refresh_token(expected_access_uid)

      refresh_tokens_hash
    end

    def update_refresh_token(expected_access_uid)
      updated = @_refresh.update(
        @_access.uid, @_access.expiration, @_csrf.encoded, expected_access_uid: expected_access_uid
      )
      if updated == false
        AccessToken.destroy(@_access.uid, store)
        raise Errors::Unauthorized, "Refresh token not found or already refreshed"
      end

      @refresh_token = @_refresh.token
      link_access_to_refresh
    end

    def link_access_to_refresh
      return unless refresh_by_access_allowed
      @_access.refresh_uid = @_refresh.uid
      @access_token = @_access.token
      @payload = @_access.payload
    end

    def create_csrf_token
      @_csrf = CSRFToken.new
      @csrf_token = @_csrf.token
    end

    def create_refresh_token
      @_refresh = RefreshToken.create(
        @_csrf.encoded,
        @_access.uid,
        @_access.expiration,
        store,
        refresh_payload,
        namespace,
        JWTSessions.custom_refresh_expiration(@_refresh_exp)
      )
      @refresh_token = @_refresh.token
      link_access_to_refresh
    end

    def create_access_token
      @_access = AccessToken.create(
        @_csrf.encoded,
        payload,
        store,
        JWTSessions.custom_access_expiration(@_access_exp)
      )
      @access_token = @_access.token
    end
  end
end
