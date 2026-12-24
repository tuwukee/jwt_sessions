module JWTSessions
  module Errors
    # base class of all errors
    class Error < RuntimeError; end
    # a missing setting or method; HTTP 500
    class Malconfigured < Error; end
    # a token lacks a claim the gem needs; HTTP 401
    class InvalidPayload < Error; end
    # a token is missing, invalid, flushed or already used, or the CSRF token doesn't match; HTTP 401
    class Unauthorized < Error; end
    # JWT claims are invalid
    class ClaimsVerification < Unauthorized; end
    # a token is expired
    class Expired < ClaimsVerification; end
  end
end
