# frozen_string_literal: true

JWTSessions.algorithm = 'HS256'
JWTSessions.signing_key = 'test-signing-key-of-at-least-32-bytes'
JWTSessions.token_store = ENV['STORE_ADAPTER'] || 'redis'
